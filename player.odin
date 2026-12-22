package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:sort"
import "core:path/filepath"
import "core:math"

import og "ogui"
import tl "taglib"
import sdl "vendor:sdl3"
import gl "vendor:OpenGL"

ALBUM_COVER_ART_SIZE :: 200

SIDE_PANEL_WIDTH :: 300
FOOTER_HEIGHT :: 20
PLAYER_CONTROLS_HEIGHT :: 130
COMMAND_PALETTE_WIDTH :: 700

LIST_VIEW_ROW_HEIGHT :: 27

DARK_GRAY :: og.Color{ 29, 29, 29, 1 }
LESS_DARK_GRAY :: og.Color{ 50, 50, 50, 1 }
BG_COLOR :: DARK_GRAY
ACCENT_COLOR :: og.Color{229,148,0, 1}
LIGHT_GRAY :: og.Color{ 100, 100, 100, 1 }
TEXT_COLOR :: og.Color{ 200, 200, 200, 1}

Track :: struct {
    title: string,
    artist: string,
    album_artist: string,
    album_title: string,
    album_idx: i32,
    file_path: string,
    file_name: string,
}

Album :: struct {
    title: string,
    title_length_px: f32,

    artist: string,
    cover_art_path: string,
    cover_art_cache_entry_idx: i32,
    tracks: [dynamic]^Track,
}

Command_Palette :: struct {
    bounds: og.Rect,
    is_open: bool,
}

Button :: struct {
    bounds: og.Rect,

    label: string,
    label_width_px: f32   // String width in pixels
}

Window_Header :: struct {
    bounds: og.Rect
}

Sidebar :: struct {
    bounds: og.Rect,
    // Invisible bounds to detect when the
    // mouse is over the line to resize the side panel
    resize_trigger_bounds: og.Rect,

    library_button: Button,
    playlist_button: Button,
}

Resizeable_Element :: union {
    ^Sidebar
}

Row_Type :: enum {
    Dummy,  // Empty row to fill the space in a list view and keep rows the same height
    Album,
    Track,
}

Row :: struct {
    type: Row_Type,
    track: ^Track,
    album: ^Album,

    /* Every row has a fixed position in list view */
    pos_y: i32,
    bounds: og.Rect,
}

List_View :: struct {
    bounds: og.Rect,
    content_height: i32,

    scroll_offset_idx: i32,
    scroll_offset_in_px: i32,

    album_column: i32,
    track_title_column: i32,
    artist_column: i32,

    rebuild_rows: bool,
    data: [dynamic]Row,

    hovered_row_idx: i32,
    selected_row_idx: i32
}

Artist_List_Item :: struct {
    name: string,
    albums: [dynamic]^Album
}

App_State :: struct {
    running: bool,

    window_width: i32,
    window_height: i32,

    font_size: f32,
    default_font: og.Font,
    //fonts: map[i32]og.Font

    library_path: string,

    current_resizing_element: Resizeable_Element,

    command_palette: Command_Palette,
    window_header: Window_Header,
    sidebar: Sidebar,
    list_view: List_View,
    player_controls_panel: og.Rect,
    footer: og.Rect,

    /* Built on startup; After that do not modify */
    tracks: [dynamic]Track,
    albums: [dynamic]Album,
    artists: [dynamic]Artist_List_Item,

    currently_playing_track: ^Track,

    selected_artist_idx: i32,
    selected_album_idx: i32,

}

s: ^App_State

main :: proc() {
    window, ok := og.init({.VIDEO},
        "MusicPlayerV2",
        2000,
        1500,
        {.RESIZABLE, .BORDERLESS})

    ensure(ok)
    defer og.unload()

    s = new(App_State)
    s.font_size = 15
    //s.library_path = "/home/salakris/Music"
    s.library_path = "D:\\Music"


    s.default_font, ok = og.load_font("./assets/Inter-Medium.ttf", s.font_size)
    defer og.unload_font(&s.default_font)

    gl.Enable(gl.SCISSOR_TEST);
    // vsync enabled
    enabled := sdl.GL_SetSwapInterval(0)
    if !enabled {
        fmt.eprintln("Vsync not enabled: ", sdl.GetError())
    }

    s.window_width, s.window_height = og.update_projection()
    layout_compute(true)

    ew_resize_cursor := sdl.CreateSystemCursor(.EW_RESIZE)
    defer sdl.DestroyCursor(ew_resize_cursor)

    if ok := sdl.SetWindowHitTest(window, window_hit_test, nil); !ok {
        fmt.eprintln("Failed to set window hit test: ", sdl.GetError())
        return
    }

    if ok := sdl.StartTextInput(window); !ok {
        fmt.eprintln("Failed to start text input: ", sdl.GetError())
        return
    }

    scan_for_tracks(s.library_path)
    create_albums()
    create_artists()

    frame_ns :: 16_666_667 // 1 second / 60 frames

    s.running = true
    main_loop: for s.running {
        start_ns := sdl.GetTicksNS()

        event: sdl.Event
        // @todo: what about WaitEvent
        for sdl.PollEvent(&event) {
            #partial switch event.type {
            case .QUIT:
                s.running = false
                break
            case .WINDOW_RESIZED:
            case .WINDOW_PIXEL_SIZE_CHANGED:
                w, h := og.update_projection()
                s.window_width = w
                s.window_height = h

                layout_compute()
                break
            case .KEY_DOWN:
                on_key_down(event)
                break
            case .MOUSE_WHEEL:
                x, y := event.wheel.mouse_x, event.wheel.mouse_y
                up := event.wheel.y == 1
                down := event.wheel.y == -1
                // Mouse is in list view
                if sdl.PointInRectFloat({x, y}, s.list_view.bounds) {
                    if down && len(s.list_view.data) > 0 {
                        last_row := s.list_view.data[len(s.list_view.data)-1]
                        actual_y := get_list_view_row_actual_y(last_row)
                        if actual_y < s.list_view.bounds.h {
                            fmt.println("end of list view")
                            break
                        }

                        s.list_view.scroll_offset_idx += 5
                        s.list_view.scroll_offset_in_px = s.list_view.scroll_offset_idx * LIST_VIEW_ROW_HEIGHT
                    }
                    if up && len(s.list_view.data) > 0 {
                        res := s.list_view.scroll_offset_idx - 5
                        if res >= 0 {
                            s.list_view.scroll_offset_idx -= 5
                            s.list_view.scroll_offset_in_px = s.list_view.scroll_offset_idx * LIST_VIEW_ROW_HEIGHT
                        } else {
                            s.list_view.scroll_offset_idx = 0
                            s.list_view.scroll_offset_in_px = s.list_view.scroll_offset_idx * LIST_VIEW_ROW_HEIGHT
                        }
                    }

                }

                break
            case .MOUSE_BUTTON_DOWN:
                if event.button.button == sdl.BUTTON_LEFT {
                    if sdl.PointInRectFloat({event.button.x, event.button.y}, s.list_view.bounds) {
                        if row_idx, ok := get_row_under_cursor({event.button.x, event.button.y}); ok {
                            fmt.println("selected_row: ", s.list_view.data[row_idx+s.list_view.scroll_offset_idx].track)
                        }
                    }

                    if sdl.PointInRectFloat({event.button.x, event.button.y}, s.sidebar.resize_trigger_bounds) {
                        s.current_resizing_element = &s.sidebar
                    }
                }
                break
            case .MOUSE_BUTTON_UP:
                s.current_resizing_element = nil
                
                break

            case .MOUSE_MOTION:
                cursor_set := sdl.SetCursor(sdl.GetDefaultCursor())
                assert(cursor_set, string(sdl.GetError()))

                if sdl.PointInRectFloat({event.button.x, event.button.y}, s.list_view.bounds) {
                    if idx, ok := get_row_under_cursor({event.button.x, event.button.y}); ok {
                        s.list_view.hovered_row_idx = idx
                    }
                }

                if sdl.PointInRectFloat({event.button.x, event.button.y}, s.sidebar.resize_trigger_bounds) {
                    cursor_set = sdl.SetCursor(ew_resize_cursor)
                    assert(cursor_set, string(sdl.GetError()))
                }

                if event.motion.state == sdl.BUTTON_LMASK && event.motion.x >= 0 {
                    element := s.current_resizing_element

                    if panel, ok := element.(^Sidebar); ok {
                        panel.bounds.w = event.motion.x
                        panel.resize_trigger_bounds.x = event.motion.x
                        layout_compute()
                    }
                }

                break
            }
        }

        update()

        gl.ClearColor(BG_COLOR.r/255, BG_COLOR.g/255, BG_COLOR.b/255, 1)
        gl.Clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT)

        render()

        sdl.GL_SwapWindow(window)
        free_all(context.temp_allocator)

        elapsed_ns := sdl.GetTicksNS() - start_ns
        if elapsed_ns < frame_ns {
            sdl.DelayNS(frame_ns - elapsed_ns)
        }
    }

    shutdown()
}

window_hit_test :: proc "c" (win: ^sdl.Window, p: ^sdl.Point, data: rawptr) -> sdl.HitTestResult {
    edge :: 8
    w, h: i32
    if !sdl.GetWindowSizeInPixels(win, &w, &h) do return .NORMAL

    left   := p.x < edge
    right  := p.x >= w - edge
    top    := p.y < edge
    bottom := p.y >= h - edge

    // 30 header heigth
    if p.y < 30 do return .DRAGGABLE

    if top && left     do return .RESIZE_TOPLEFT
    if top && right    do return .RESIZE_TOPRIGHT
    if bottom && left  do return .RESIZE_BOTTOMLEFT
    if bottom && right do return .RESIZE_BOTTOMRIGHT

    if left   do return .RESIZE_LEFT
    if right  do return .RESIZE_RIGHT
    if top    do return .RESIZE_TOP
    if bottom do return .RESIZE_BOTTOM

    return .NORMAL
}

rebuild_rows :: proc() {
    /*offset_in_px := s.list_view.scroll_offset_idx * LIST_VIEW_ROW_HEIGHT
    for &row, i in s.list_view.data {
        row.bounds.y -= f32(offset_in_px)
    }*/

}

build_list_view :: proc() {
    clear(&s.list_view.data)

    pos_x := s.sidebar.bounds.x + s.sidebar.bounds.w + 2
    pos_y := s.list_view.bounds.y
    for &a, a_idx in s.albums {
        row := Row{
            type = .Album,
            album = &a,
            bounds = og.Rect{
                pos_x,
                f32(pos_y),
                f32(s.window_width) - pos_x,
                LIST_VIEW_ROW_HEIGHT
            }
        }
        append(&s.list_view.data, row)
        pos_y += LIST_VIEW_ROW_HEIGHT

        start_y := pos_y

        for t, t_idx in a.tracks {
            row := Row{
                type = .Track,
                track = t,
                bounds = og.Rect{
                    pos_x,
                    f32(pos_y),
                    f32(s.window_width) - pos_x,
                    LIST_VIEW_ROW_HEIGHT
                }
            }
            append(&s.list_view.data, row)
            pos_y += LIST_VIEW_ROW_HEIGHT
        }

        // @note: Album cover size is 200x200
        // If album does not have enough tracks to fill the 200px on y-axis
        // then add dummy rows to fill the empty space
        album_height := pos_y - start_y
        if album_height >= ALBUM_COVER_ART_SIZE {
            continue
        }

        diff := ALBUM_COVER_ART_SIZE - album_height
        dummy_row_count := math.ceil(f32(diff / LIST_VIEW_ROW_HEIGHT))

        for _ in 0..<i32(dummy_row_count) {
            dummy_row := Row{
                type = .Dummy,
                bounds = og.Rect{
                    pos_x,
                    f32(pos_y),
                    f32(s.window_width) - pos_x,
                    LIST_VIEW_ROW_HEIGHT
                }
            }
            append(&s.list_view.data, dummy_row)
            pos_y += LIST_VIEW_ROW_HEIGHT
        }
    }

    s.list_view.content_height = i32(pos_y)
    fmt.println("Max height: ", pos_y)
}

@(private = "file")
scan_for_tracks :: proc(current_working_dir: string) {
    data, err := os.read_directory_by_path(current_working_dir, 0, context.allocator)
    if err != nil {
        //log.errorf("Could not read the dir: %v; Current working dir: %s", err, current_working_dir)
        return
    }
    defer delete(data)

    sort.quick_sort_proc(data[:], proc(a, b: os.File_Info) -> int {
        x, err_x := strings.to_lower(a.name, context.temp_allocator)
        y, err_y := strings.to_lower(b.name, context.temp_allocator)

        if x < y do return -1
        if x > y do return 1
        return 0
    })

    for d in data {
        if d.type == .Directory {
            scan_for_tracks(d.fullpath)
        } else if d.type == .Regular {
            if filepath.ext(d.fullpath) == ".mp3" || filepath.ext(d.fullpath) == ".flac" || filepath.ext(d.fullpath) == ".wav" {
                track, err := create_track(d.name, d.fullpath)
                if err != nil {
                    //log.errorf("Could not create a track; path: %s; Err: %v", d.fullpath, err)
                    continue
                }
                append(&s.tracks, track)
            }
        }
    }
}

@(private = "file")
create_track :: proc(file_name: string, file_path: string) -> (Track, tl.Error) {
    tag, tl_error := tl.get_tag(file_path)
    if tl_error != nil {
        //log.errorf("Failed to read %s metadata; Err: %v", file_path, tl_error)
        return {}, tl_error
    }
    defer tl.tag_destroy(&tag)

    title := tag.title
    if len(title) == 0 {
        title = file_name
    }

    track := Track{
        title = strings.clone(title),
        artist = strings.clone(tag.artist),
        album_artist = strings.clone(tag.album_artist),
        album_title = strings.clone(tag.album),
        file_name = strings.clone(file_name),
        file_path = strings.clone(file_path)
    }

    return track, nil
}

create_artists :: proc(){
    tmp_artists: map[string]i32
    defer delete(tmp_artists)

    for &album in s.albums {
        artist_idx, exists := tmp_artists[album.artist]
        if exists {
            artist := s.artists[artist_idx]
            append(&artist.albums, &album)
        } else {
            new_item := Artist_List_Item{
                name = album.artist
            }
            append(&new_item.albums, &album)

            idx := i32(len(s.artists))
            tmp_artists[album.artist] = idx

            append(&s.artists, new_item)
        }
    }
}

@(private = "file")
create_albums :: proc() {
    tmp_album_map : map[string]i32
    defer delete(tmp_album_map)

    for &track, it_idx in s.tracks {
        dir := filepath.dir(string(track.file_path))
        album_identifier := fmt.aprintf("%s_%s", dir, track.album_title, context.temp_allocator)

        album_idx, album_exists := tmp_album_map[album_identifier]
        if !album_exists {
            album_idx = i32(len(s.albums))
            //album_cover := find_album_cover(dir)

            artist := len(track.album_artist) > 0 ? track.album_artist : track.artist
            album := Album{
                title = track.album_title,
                title_length_px = og.measure_text(&s.default_font, track.album_title),
                artist = artist,
                //cover_art_path = album_cover,
                cover_art_cache_entry_idx = -1
            }
            tmp_album_map[album_identifier] = album_idx
            append(&s.albums, album)
        }
        
        album := &s.albums[album_idx]
        append(&album.tracks, &track)
        track.album_idx = album_idx
    }

    for a in s.albums {
        sort.quick_sort_proc(a.tracks[:], proc(a, b: ^Track) -> int {
            x, err_x := strings.to_lower(string(a.file_name), context.temp_allocator)
            y, err_y := strings.to_lower(string(b.file_name), context.temp_allocator)

            if x < y do return -1
            if x > y do return 1
            return 0
        })
    }
}

shutdown :: proc() {
    if len(s.tracks) > 0 {
        delete(s.list_view.data)

        for a in s.artists {
            delete(a.albums)
        }

        for a in s.albums {
            //delete(a.cover_art_path)
            delete(a.tracks)
        }
        delete(s.albums)

        for t in s.tracks {
            delete(t.title)
            delete(t.artist)
            delete(t.album_artist)
            delete(t.album_title)
            delete(t.file_path)
            delete(t.file_name)
        }
        delete(s.tracks)
    }

    free(s)
}

on_key_down :: proc(e: sdl.Event) {
    if s.command_palette.is_open {
        if e.key.key == sdl.K_ESCAPE {
            s.command_palette.is_open = false
        }
        return
    }

    main_view_on_key_down(e)
}

main_view_on_key_down :: proc(e: sdl.Event) {
    mod := e.key.mod
    key := e.key.key
    fmt.println(mod, key)


    if key == sdl.K_R { // Open command palette
        fmt.println("resize")
        /*s.font_size += 1
        og.font_resize(&s.default_font, s.font_size)*/
    }

    // Main view if command palette is not open
    if !s.command_palette.is_open {
        if sdl.KMOD_LCTRL <= mod && key == sdl.K_P { // Open command palette
            s.command_palette.is_open = true
        }
    }

}

update :: proc() {
    /*if s.list_view.rebuild_rows {
        rebuild_rows()
        s.list_view.rebuild_rows = false
    }*/
}

render :: proc() {
    header_render()
    footer_render()
    sidebar_render()
    player_controls_render()
    list_view_render()


    if s.command_palette.is_open {
        command_palette_render()
    }
}

// Get row.bounds.y when scroll offset is applied
get_list_view_row_actual_y :: proc(row: Row) -> f32 {
    return row.bounds.y - f32(s.list_view.scroll_offset_in_px)
}

// Return row index
get_row_under_cursor :: proc(point: sdl.FPoint) -> (idx: i32, ok: bool) {
    list := s.list_view

    row_idx : i32 = -1

    for row, i in s.list_view.data[s.list_view.scroll_offset_idx:] {
        actual_y := get_list_view_row_actual_y(row)
        if actual_y > s.list_view.bounds.h do break // rows not visible anymore

        if sdl.PointInRectFloat(point, {row.bounds.x, actual_y, row.bounds.w, row.bounds.h}) {
            row_idx = i32(i)
            return row_idx, true
        }

    }

    return row_idx, false

}

header_render :: proc() {
    og.draw_rect_ex(s.window_header.bounds, og.BLACK)
}

list_view_render :: proc() {
    scissor_start(
        i32(s.list_view.bounds.x),
        i32(s.list_view.bounds.y),
        i32(s.list_view.bounds.w),
        i32(s.list_view.bounds.h))

    pos_y : f32 = s.list_view.bounds.y

    og.text_batch_begin(&s.default_font)

    for row, i in s.list_view.data[s.list_view.scroll_offset_idx:] {
        pos_y = get_list_view_row_actual_y(row)

        if pos_y > s.list_view.bounds.h do break

        if row.type == .Album {
            text_y := ((row.bounds.h - s.default_font.line_height) / 2) + pos_y
            text_x := row.bounds.x + 10

            og.text_batch_add(&s.default_font, row.album.title, {text_x, text_y}, ACCENT_COLOR)

            line_x := text_x + row.album.title_length_px + 5
            og.draw_rect_ex({line_x, pos_y + row.bounds.h / 2, f32(s.window_width) - line_x, 2}, LIGHT_GRAY)
        }

        if row.type == .Track {
            color := i % 2 == 0 ? BG_COLOR : LESS_DARK_GRAY
            og.draw_rect_ex({row.bounds.x, pos_y, row.bounds.w, row.bounds.h}, color)

            // center text relative to row bounds
            text_y := ((row.bounds.h - s.default_font.line_height) / 2) + pos_y
            text_x := row.bounds.x + 10

            // hover highlight
            text_color := TEXT_COLOR
            if i32(i) == s.list_view.hovered_row_idx {
                og.draw_rect_ex({row.bounds.x, pos_y, row.bounds.w, row.bounds.h}, og.ORANGE)
                text_color = og.BLACK
            } 

            og.text_batch_add(&s.default_font, row.track.title, {text_x, text_y}, text_color)
            og.text_batch_add(&s.default_font, row.track.artist, {text_x + 500, text_y}, text_color)
            og.text_batch_add(&s.default_font, row.track.album_title, {text_x + 1000, text_y}, text_color)
        }


        if row.type == .Dummy {
            og.draw_rect_ex({row.bounds.x, pos_y, row.bounds.w, row.bounds.h}, BG_COLOR)
        }
    }
    og.text_batch_draw(&s.default_font)

    scissor_end()
}

command_palette_render :: proc() {
    element := s.command_palette
    assert(element.is_open, "This should not render if is_open is false")

    // Draw the border
    border_width : f32 = 1
    bg := og.Rect{
        f32(element.bounds.x-border_width),
        f32(element.bounds.y-border_width),
        f32(element.bounds.w+(2*border_width)),
        f32(element.bounds.h+(2*border_width))
    }
    og.draw_rect_ex(bg, ACCENT_COLOR, {20, 20, 20, 20})
    og.draw_rect_ex(element.bounds, BG_COLOR, {20, 20, 20, 20})
}

// gl.Scissor reads 0 coors from bottom left
// this filps them to top left
scissor_start :: proc(x, y, w, h: i32) {
    gl_y := s.window_height - (y + h)
    gl.Scissor(x, gl_y, w, h)
}

scissor_end :: proc() {
    gl.Scissor(0, 0, s.window_width, s.window_height);
}

sidebar_render :: proc() {
    scissor_start(i32(s.sidebar.bounds.x),
        i32(s.sidebar.bounds.y),
        i32(s.sidebar.bounds.w),
        i32(s.sidebar.bounds.h))

    og.draw_rect_ex(s.sidebar.bounds, BG_COLOR)

    // Music button tests
    {
        btn := og.Rect{
            x = 10,
            y = s.sidebar.bounds.y + 10,
            w = 100,
            h = 30
        }
        og.draw_rect_ex(btn, LESS_DARK_GRAY, {10, 10, 10, 10})
        text_y := center_text_y(btn)
        og.draw_text("Library", {btn.x + 20, text_y}, og.WHITE, &s.default_font)

        btn2 := og.Rect{
            x = 120,
            y = s.sidebar.bounds.y + 10,
            w = 100,
            h = 30
        }
        og.draw_rect_ex(btn2, LESS_DARK_GRAY, {10, 10, 10, 10})
        text1_y := center_text_y(btn2)
        og.draw_text("Playlists", {btn2.x + 20, text1_y}, og.WHITE, &s.default_font)
    }

    // render artist list
    {
        pos_y : f32 = 70
        for a in s.artists {
            og.draw_text(a.name, {20, pos_y}, TEXT_COLOR, &s.default_font)
            pos_y += LIST_VIEW_ROW_HEIGHT
        }
    }

    scissor_end()

    // Vertical line
    og.draw_rect_ex({s.sidebar.bounds.w, s.sidebar.bounds.y, 2, s.sidebar.bounds.h}, LIGHT_GRAY)
}

center_text_y :: proc(b: og.Rect) -> f32 {
    return ((b.h - s.default_font.line_height) / 2) + b.y
}

player_controls_render :: proc() {
    e := s.player_controls_panel
    og.draw_rect_ex(e, BG_COLOR)

    // draw line
    line_width :: 2
    line := og.Rect{
        e.x,
        e.y,
        e.w,
        line_width
    }
    og.draw_rect_ex(line, LIGHT_GRAY)



    //controls
    {
        play_pause := og.Rect{
            e.x + f32(s.window_width / 2) - 25,
            e.y + 15,
            50,
            50
        }
        og.draw_rect_ex(play_pause, og.WHITE, {100,100,100,100})

    }


    // draw progress bar for music
    progress_bar_w := f32(s.window_width) * 0.5
    progress_bar := og.Rect{
        e.x + (progress_bar_w / 2),
        e.y + 80,
        progress_bar_w,
        3
    }
    og.draw_rect_ex(progress_bar, LIGHT_GRAY, {10,10,10,10})

    dot := og.Rect{
        progress_bar.x,
        progress_bar.y - (5-1.5),
        10,
        10
    }
    og.draw_rect_ex(dot, ACCENT_COLOR, {10,10,10,10})
}

footer_render :: proc() {
    og.draw_rect_ex(s.footer, TEXT_COLOR)
    og.draw_text(fmt.tprintf("Tracks: %i   Albums: %i", len(s.tracks), len(s.albums)), {s.footer.x, s.footer.y}, og.BLACK, &s.default_font)
}

// Resize or reposition elements based on window size
layout_compute :: proc(is_init: bool = false) {
    cp_height := 0.75 * f32(s.window_height) // 85% of the window height
    pos_x := f32(s.window_width/2) - COMMAND_PALETTE_WIDTH/2
    pos_y := f32(s.window_height/2) - cp_height/2
    s.command_palette.bounds = og.Rect{pos_x, pos_y, COMMAND_PALETTE_WIDTH, cp_height}

    s.window_header.bounds = og.Rect{0, 0, f32(s.window_width), 30}

    s.footer = og.Rect{0, f32(s.window_height - FOOTER_HEIGHT), f32(s.window_width), f32(FOOTER_HEIGHT)}
    s.player_controls_panel = og.Rect{
        0,
        f32(s.window_height - PLAYER_CONTROLS_HEIGHT) - s.footer.h,
        f32(s.window_width),
        f32(PLAYER_CONTROLS_HEIGHT)
    }

    sidebar_w := is_init ? SIDE_PANEL_WIDTH : s.sidebar.bounds.w
    s.sidebar.bounds = og.Rect{
        0,
        s.window_header.bounds.h,
        f32(sidebar_w),
        f32(s.player_controls_panel.y) - s.window_header.bounds.h
    }
    s.sidebar.resize_trigger_bounds = og.Rect{ s.sidebar.bounds.w, 0, 20, s.sidebar.bounds.h }

    s.list_view.bounds = og.Rect{
        s.sidebar.bounds.x + s.sidebar.bounds.w,
        s.window_header.bounds.h,
        f32(s.window_width) - s.sidebar.bounds.w,
        f32(s.player_controls_panel.y) - s.window_header.bounds.h
    }

    build_list_view()
}

