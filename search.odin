package main

import "core:strings"
import "core:fmt"
import "core:slice"
import "core:sort"
import "core:unicode/utf8"

Album_Title_Key :: string
Artist_Name_Key :: string

// Command palette search entry point. Gets input from `s.command_palette.input`
// Filter with trigrams and apply jaccard distance algorithm
search :: proc() {
    clear(&s.command_palette.search_results)

    if len(s.command_palette.input) >= 3 {
        str := utf8.runes_to_string(s.command_palette.input[:], context.temp_allocator)
        input_trigrams := to_trigrams(str)
        defer delete(input_trigrams)

        run_artist_search(str, input_trigrams)
        run_album_search(str, input_trigrams)

        sort.quick_sort_proc(s.command_palette.search_results[:], proc(x, y: Search_Result_Row) -> int {
            if x.similarity > y.similarity do return -1
            if x.similarity < y.similarity do return 1
            return 0
        })
    }
}

@(private = "file")
run_album_search :: proc(input: string, input_trigrams: [dynamic]string) {
    album_search_results: [dynamic]Album_Idx
    defer delete(album_search_results)

    for t, value in s.album_inverted_idx {
        if slice.contains(input_trigrams[:], t) {
            append(&album_search_results, ..value[:])
        }
    }

    unique_albums: map[string]Album_Idx
    defer delete(unique_albums)

    for album_idx in album_search_results {
        album := &s.albums[album_idx]
        if album == nil {
            fmt.println("could not find alubm: ", album_idx)
            continue
        }

        album_key := fmt.tprintf("%s-%s", album.title, album.artist)

        _, exists := unique_albums[album_key]
        if exists do continue
        unique_albums[album_key] = album_idx


        j := jaccard_similarity(input, album.title)
        if j > 0 {
            row := Search_Result_Row{
                type = .Album,
                album = album,
                similarity = j
            }
            append(&s.command_palette.search_results, row)
        }
    }
}

@(private = "file")
run_artist_search :: proc(input: string, input_trigrams: [dynamic]string) {
    artist_search_results: [dynamic]Artist_Idx
    defer delete(artist_search_results)

    // Only get artists which contain input trigrams
    // TODO: album_inverted_idx
    for t, value in s.artist_inverted_idx {
        if slice.contains(input_trigrams[:], t) {
            append(&artist_search_results, ..value[:])
        }
    }

    unique_artists: map[i32]i32
    defer delete(unique_artists)

    for artist_idx in artist_search_results {
        _, exists := unique_artists[artist_idx]
        if exists do continue
        unique_artists[artist_idx] = artist_idx

        artist := &s.artists[artist_idx]

        j := jaccard_similarity(input, artist.name)
        if j > 0 {
            row := Search_Result_Row{
                type = .Artist,
                artist = artist,
                similarity = j
            }
            append(&s.command_palette.search_results, row)
        }
    }
}

/*
   ```
   singer: sin  ing  nge  ger          A = 4
   songer: son  ong  nge  ger          B = 4
   shared: nge  ger                    s = 2
   ```

   **Jaccard similarity**
   ```J = s / (A + B - s)```
   ```J = 2 / (4 + 4 - 2) = 2/6 = 0.333 ```

   Jaccard distance = ```1-J = 0.667 ```
 */
@(private = "file")
jaccard_similarity :: proc(s1: string, s2: string) -> f32 {
    s1_lower := strings.to_lower(s1); defer delete(s1_lower)
    s2_lower := strings.to_lower(s2); defer delete(s2_lower)

    foo := strings.fields(s1_lower); defer delete(foo)
    slice.sort(foo)

    bar := strings.fields(s2_lower); defer delete(bar)
    slice.sort(bar)

    f := strings.join(foo, " "); defer delete(f)
    b := strings.join(bar, " "); defer delete(b)

    t1 := to_trigrams(f); defer delete(t1)
    t2 := to_trigrams(b); defer delete(t2)

    shared := 0
    for t in t1 {
        if slice.contains(t2[:], t) {
            shared += 1
        }
    }

    j := f32(shared) / f32(len(t1) + len(t2) - shared)
    return j
}

/*
   Single string can have duplicate qgrams
   ```
   ababa => ab x 2 & ba x 2
   ```
*/ 
@(private = "file")
remove_duplicates :: proc(s: []string) -> []string {
    slice.sort(s)
    u := 0

    for i := 0; i < len(s); i += 1 {
        if u == 0 || s[i] != s[u-1] {
            s[u] = s[i]
            u += 1
        } else {
            delete(s[i])
        }
    }
    return s[:u]
}

build_artist_trigram_index :: proc(data: [dynamic]Artist) -> map[Artist_Name_Key][dynamic]Artist_Idx {
    trigram_index: map[Artist_Name_Key][dynamic]Artist_Idx

    for artist, idx in data {
        trigrams := to_trigrams(artist.name)

        defer {
			for t in trigrams do delete(t)
			delete(trigrams)
		}

        append_to_index(&trigram_index, &trigrams, i32(idx))
    }
    return trigram_index
}

build_album_trigram_index :: proc(data: [dynamic]Album) -> map[Album_Title_Key][dynamic]Album_Idx {
    trigram_index := make(map[Album_Title_Key][dynamic]Album_Idx)

    for album, idx in data {
        trigrams := to_trigrams(album.title)

        defer {
			for t in trigrams do delete(t)
			delete(trigrams)
		}

        append_to_index(&trigram_index, &trigrams, i32(idx))
    }

    return trigram_index
}

@(private = "file")
append_to_index :: proc(trigram_index: ^map[string][dynamic]i32, trigrams: ^[dynamic]string, item_idx: i32) {
    unique := remove_duplicates(trigrams[:])
    resize(trigrams, len(unique))

    for t in trigrams {
        list, exists := trigram_index[t]
        if exists {
            append(&list, item_idx)
            trigram_index[t] = list
        } else {
            key := strings.clone(t)
            trigram_index[key] = make([dynamic]i32, 1)
            trigram_index[key][0] = item_idx
        }
    }
}

to_trigrams :: proc(input: string) -> [dynamic]string {
    chunk :: 3

    input_lower := strings.to_lower(input)
    defer delete(input_lower)

    trigrams: [dynamic]string

    if len(input_lower) <= chunk {
        append(&trigrams, strings.clone(input_lower))
        return trigrams
    }

    for i := 0; i < len(input_lower); i += 1 {
        if i + chunk >= len(input_lower) {
            slice := strings.clone(input_lower[i:len(input)])
            append(&trigrams, slice)
            break
        } 

        slice := strings.clone(input_lower[i:i+chunk])
        append(&trigrams, slice)
    }

    return trigrams
}

// k: tolerance/max distance allowed
// Lemma: `Esko Ukkonen` paper
min_shared_trigrams :: proc(s1: string, s2: string, q: int, k: int) -> int {
    m := len(s1)
    n := len(s2)

    s := (m > n ? m : n) - q + 1 - q*k
    return s > 0 ? s : 0
}

