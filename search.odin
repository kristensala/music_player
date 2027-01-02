package main

import "core:strings"
import "core:slice"
import "core:sort"
import "core:unicode/utf8"
import "core:fmt"

Command :: enum {
    Create_Playlist,
    Change_Library_Path,
    Change_Theme
}

Result_Row_Type :: enum {
    Command,
    Track,
    Album,
    Artist
}

Search_Result_Row :: struct {
    type: Result_Row_Type,
    track: ^Track,
    album: ^Album,
    artist: ^Artist,
    cmd: Command,

    similarity: f32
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

search :: proc() {
    clear(&s.command_palette.search_results)

    if len(s.command_palette.input) >= 3 {
        result: [dynamic]i32
        defer delete(result)

        str := utf8.runes_to_string(s.command_palette.input[:], context.temp_allocator)
        tri := to_trigrams(str)
        defer delete(tri)

        for t, value in s.artist_inverted_idx {
            if slice.contains(tri[:], t) {
                append(&result, ..value[:])
            }
        }

        unique_artists: map[i32]i32
        defer delete(unique_artists)

        for artist_idx in result {
            _, exists := unique_artists[artist_idx]
            if exists do continue
            unique_artists[artist_idx] = artist_idx

            artist := &s.artists[artist_idx]

            j := jaccard_similarity(str, artist.name)
            if j > 0 {
                row := Search_Result_Row{
                    type = .Artist,
                    artist = artist,
                    similarity = j
                }
                append(&s.command_palette.search_results, row)
            }
        }

        sort.quick_sort_proc(s.command_palette.search_results[:], proc(x, y: Search_Result_Row) -> int {
            if x.similarity > y.similarity do return -1
            if x.similarity < y.similarity do return 1
            return 0
        })
    }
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

build_artist_trigram_index :: proc(data: []Artist) -> map[string][dynamic]i32 {
    trigram_index: map[string][dynamic]i32

    for artist, idx in data {
        trigrams := to_trigrams(artist.name)

        defer {
			for t in trigrams do delete(t)
			delete(trigrams)
		}

		unique := remove_duplicates(trigrams[:])
		resize(&trigrams, len(unique))

        for t in trigrams {
            list, exists := trigram_index[t]
            if exists {
                append(&list, i32(idx))
                trigram_index[t] = list
            } else {
                key := strings.clone(t)
                trigram_index[key] = make([dynamic]i32, 1)
                trigram_index[key][0] = i32(idx)
            }
        }
    }
    return trigram_index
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

