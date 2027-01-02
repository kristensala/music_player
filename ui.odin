package main

import "core:fmt"
import "core:unicode/utf8"

import gl "vendor:OpenGL"
import ma "vendor:miniaudio"
import sdl "vendor:sdl3"
import og "ogui"

LINE_THICKNESS :: 1
PADDING_RIGHT :: 5
DEFAULT_RADIUS :: og.Vec4{5, 5, 5, 5}

Player_Controls_Panel :: struct {
    bounds: og.Rect,
    currently_playing_bounds: og.Rect,
    progress_bar: og.Rect,
}

Window_Header :: struct {
    bounds: og.Rect,
    library_button: Button,
    playlist_button: Button,
}

Scroll_State :: struct {
    offset_y: f32
}

Sidebar :: struct {
    bounds: og.Rect,
    dragging: bool,

    scroll: Scroll_State,
}

Context_Menu :: struct {
    bounds: og.Rect,
    is_open: bool,
    track: ^Track,
}

Command_Palette :: struct {
    bounds: og.Rect,
    is_open: bool,

    input: [dynamic]rune,
    cursor_pos_in_input: i32,

    search_results: [dynamic]Search_Result_Row
}

draw :: proc() {
    draw_header()
    draw_sidebar()
    draw_track_list()
    draw_player_controls()
    draw_footer()

    if s.command_palette.is_open {
        draw_command_palette()
    }

    if s.context_menu.is_open {
        draw_context_menu()
    }
}

draw_header :: proc() {
    og.draw_rect_ex(s.window_header.bounds, LESS_DARK_GRAY)

    // header bottom line
    b := s.window_header.bounds
    og.draw_rect_ex({0, b.y + b.h - LINE_THICKNESS, b.w, LINE_THICKNESS}, og.ORANGE)

    btn_y :: 6.5
    // Library button
    {
        s.window_header.library_button.bounds.x = 20
        s.window_header.library_button.bounds.y = btn_y
        library_button := s.window_header.library_button

        library_border_color := LIGHT_GRAY
        if library_button.is_active {
            // Increase the height to hide the header bottom border under the button
            library_button.bounds.h = s.window_header.library_button.bounds.h + 2
            library_border_color = og.ORANGE
        }

        og.draw_rect_ex({
            library_button.bounds.x-LINE_THICKNESS,
            library_button.bounds.y-LINE_THICKNESS,
            library_button.bounds.w + 2*LINE_THICKNESS, 
            library_button.bounds.h
        }, library_border_color, {6, 6, 0, 0})

        draw_header_button(library_button)

        if clicked(library_button.bounds) {
            s.window_header.library_button.is_active = true
            s.window_header.playlist_button.is_active = false
        }
    }

    // Playlist button
    {
        // Move relative to the library button
        s.window_header.playlist_button.bounds.x = s.window_header.library_button.bounds.x + s.window_header.library_button.bounds.w + 10
        s.window_header.playlist_button.bounds.y = btn_y
        playlist_btn := s.window_header.playlist_button

        playlist_border_color := LIGHT_GRAY
        if s.window_header.playlist_button.is_active {
            // Increase the height to hide the header bottom border under the button
            playlist_btn.bounds.h = s.window_header.playlist_button.bounds.h + 2
            playlist_border_color = og.ORANGE
        }

        og.draw_rect_ex({
            playlist_btn.bounds.x-LINE_THICKNESS,
            playlist_btn.bounds.y-LINE_THICKNESS,
            playlist_btn.bounds.w + 2*LINE_THICKNESS, 
            playlist_btn.bounds.h
        }, playlist_border_color, {6, 6, 0, 0})

        draw_header_button(playlist_btn)

        if clicked(playlist_btn.bounds) {
            s.window_header.playlist_button.is_active = true
            s.window_header.library_button.is_active = false
        }
    }


    // @TODO: currently randomly positioned; Just for visuals, they don't do anything
    // Window control buttons
    {
        og.draw_texture(s.asset.window_close_icon_texture, {
            f32(s.window_width) - s.asset.window_close_icon_texture.width,
            5,
            20,20
        })

        og.draw_texture(s.asset.window_maximize_icon_texture, {
            f32(s.window_width) - 20 - 40,
            5,
            20,20
        })

        og.draw_texture(s.asset.window_minimize_icon_texture, {
            f32(s.window_width) - 20 - 70,
            5,
            20,20
        })
    }
}

draw_footer :: proc() {
    og.draw_rect_ex(s.footer, LESS_DARK_GRAY)
    og.draw_rect_ex({
        s.footer.x,
        s.footer.y,
        s.footer.w,
        LINE_THICKNESS
    }, og.ORANGE)

    // len(s.artists) - 1 because the first option in the artist list is "Show all"
    og.draw_text(
        fmt.tprintf("Tracks: %i   Albums: %i   Artists: %i", len(s.tracks), len(s.albums), len(s.artists)-1),
        {s.footer.x+10, s.footer.y+5}, TEXT_COLOR, &s.default_font)
}

// Position is set during input. See `input_manager.odin`
draw_context_menu :: proc() {
    s.context_menu.bounds.w = 150
    s.context_menu.bounds.h = 200

    og.draw_rect_ex(s.context_menu.bounds, TEXT_COLOR, {10, 10, 10, 10})
}

draw_sidebar :: proc() {
    // Scissor width-5 because I want to cut the text slightly before the vertical line
    scissor_start(i32(s.sidebar.bounds.x),
        i32(s.sidebar.bounds.y),
        i32(s.sidebar.bounds.w-5),
        i32(s.sidebar.bounds.h))
    {
        og.draw_rect_ex(s.sidebar.bounds, BG_COLOR)
        content_height := len(s.artists)*LIST_VIEW_ROW_HEIGHT

        // If content fits then reset the offset_y
        if f32(content_height) < s.sidebar.bounds.h {
            s.sidebar.scroll.offset_y = 0
        }

        // Handle scrolling
        if !s.command_palette.is_open {
            if hovering(s.sidebar.bounds) && f32(content_height) > s.sidebar.bounds.h {
                max_offset := f32(content_height) - s.sidebar.bounds.h

                if s.input.scroll_down && s.sidebar.scroll.offset_y <= max_offset {
                    s.sidebar.scroll.offset_y += LIST_VIEW_ROW_HEIGHT
                }

                if s.input.scroll_up {
                    if s.sidebar.scroll.offset_y - LIST_VIEW_ROW_HEIGHT < 0 {
                        s.sidebar.scroll.offset_y = 0
                    } else {
                        s.sidebar.scroll.offset_y -= LIST_VIEW_ROW_HEIGHT
                    }
                }
            }
        }

        // render artist list
        text_padding_left :: 30
        pos_y : f32 = s.sidebar.bounds.y + 10 - s.sidebar.scroll.offset_y

        og.text_batch_begin(&s.default_font)
        {
            for &a, i in s.artists {
                txt_color := TEXT_COLOR
                item_bounds := og.Rect{5, pos_y, f32(s.sidebar.bounds.w-10), LIST_VIEW_ROW_HEIGHT}

                if !s.command_palette.is_open {
                    if clicked(item_bounds) {
                        s.selected_artist_idx = i32(i)
                        s.list_view.rebuild_rows = true
                    }
                }

                if i32(i) == s.selected_artist_idx {
                    og.draw_rect_ex({
                        item_bounds.x,
                        item_bounds.y,
                        item_bounds.w,
                        item_bounds.h,
                    }, TEXT_COLOR, DEFAULT_RADIUS)
                    txt_color = og.BLACK
                }

                text_y := center_text_y(item_bounds)
                display_text: [50]u8


                if i == 0 {
                    og.text_batch_add(
                        &s.default_font, 
                        fmt.bprintf(display_text[:], "%s", a.name),
                        {item_bounds.x + 10, text_y},
                        txt_color)
                } else {
                    og.draw_texture(
                        s.asset.angle_right_icon_texture,
                        {item_bounds.x+5, text_y, 20, 20})
                    og.text_batch_add(
                        &s.default_font, 
                        fmt.bprintf(display_text[:], "%s (%i)", a.name, len(a.albums)),
                        {item_bounds.x + text_padding_left, text_y},
                        txt_color)
                }


                pos_y += LIST_VIEW_ROW_HEIGHT
            }
        }
        og.text_batch_draw(&s.default_font)
    }
    scissor_end()

    grab_area := og.Rect{
        s.sidebar.bounds.w - 5,
        s.sidebar.bounds.y,
        10,
        s.sidebar.bounds.h
    }

    // Handle sidebar resizing
    {
        if !s.command_palette.is_open {
            if clicked(grab_area) {
                s.sidebar.dragging = true
            }

            if s.sidebar.dragging {
                if s.input.mx > 200 {
                    s.sidebar.bounds.w = s.input.mx
                    grab_area.x = s.input.mx
                    layout_compute(false)
                }

                if s.input.lmb_released {
                    s.sidebar.dragging = false
                }
            }
        }
    }

    // Vertical line
    if hovering(grab_area) && !s.command_palette.is_open {
        og.draw_rect_ex({
            s.sidebar.bounds.w,
            s.sidebar.bounds.y,
            LINE_THICKNESS,
            s.sidebar.bounds.h
        }, TEXT_COLOR)

    } else {
        og.draw_rect_ex({
            s.sidebar.bounds.w,
            s.sidebar.bounds.y,
            LINE_THICKNESS,
            s.sidebar.bounds.h
        }, LIGHT_GRAY)
    }
}

draw_player_controls :: proc() {
    e := &s.player_controls_panel
    og.draw_rect_ex(e.bounds, BG_COLOR)

    // draw line
    line := og.Rect{
        e.bounds.x,
        e.bounds.y,
        e.bounds.w,
        LINE_THICKNESS
    }
    og.draw_rect_ex(line, LIGHT_GRAY)

    // controls
    {
        margin_y :: 30

        // Play pause btn
        aw := s.asset.play_icon_texture.width
        ah := s.asset.play_icon_texture.height
        play_pause_btn := og.Rect{
            e.bounds.x + f32(s.window_width / 2) - aw/2,
            e.bounds.y + margin_y,
            aw,
            ah
        }

        if !s.command_palette.is_open {
            if hovering(play_pause_btn) {
                og.draw_rect_ex(play_pause_btn, LIGHT_GRAY, DEFAULT_RADIUS)
            }
            if clicked(play_pause_btn) do handle_play_pause()
        }

        if s.audio_state == .Playing {
            og.draw_texture(s.asset.pause_icon_texture, play_pause_btn)
        } else {
            og.draw_texture(s.asset.play_icon_texture, play_pause_btn)
        }


        // Prev track btn
        aw = s.asset.backward_icon_texture.width
        ah = s.asset.backward_icon_texture.height
        previous_track_btn := og.Rect{
            play_pause_btn.x - aw/2 - 30,
            e.bounds.y + margin_y,
            aw,
            ah
        }
        if !s.command_palette.is_open {
            if hovering(previous_track_btn) {
                og.draw_rect_ex(previous_track_btn, LIGHT_GRAY, DEFAULT_RADIUS)
            }
            if clicked(previous_track_btn) do handle_prev_track()
        }
        og.draw_texture(s.asset.backward_icon_texture, previous_track_btn)


        // Next track btn
        aw = s.asset.forward_icon_texture.width
        ah = s.asset.forward_icon_texture.height
        next_track_btn := og.Rect{
            play_pause_btn.x + aw/2 + 30,
            e.bounds.y + margin_y,
            aw,
            ah
        }
        if !s.command_palette.is_open {
            if hovering(next_track_btn) {
                og.draw_rect_ex(next_track_btn, LIGHT_GRAY, DEFAULT_RADIUS)
            }
            if clicked(next_track_btn) do handle_next_track()
        }
        og.draw_texture(s.asset.forward_icon_texture, next_track_btn)

        // Shuffle btn
        aw = s.asset.shuffle_icon_texture.width
        ah = s.asset.shuffle_icon_texture.height
        shuffle_btn := og.Rect{
            play_pause_btn.x - aw/2 - 3*25,
            e.bounds.y + margin_y,
            aw,
            ah
        }
        if !s.command_palette.is_open {
            if hovering(shuffle_btn) {
                og.draw_rect_ex(shuffle_btn, LIGHT_GRAY, DEFAULT_RADIUS)
            }
            if clicked(shuffle_btn) do handle_shuffle_pressed()
        }

        if s.is_track_queue_shuffeled {
            og.draw_texture(s.asset.shuffle_active_icon_texture, shuffle_btn)
        } else {
            og.draw_texture(s.asset.shuffle_icon_texture, shuffle_btn)
        }

        // Repeat btn
        aw = s.asset.repeat_icon_texture.width
        ah = s.asset.repeat_icon_texture.height
        repeat_btn := og.Rect{
            play_pause_btn.x + aw/2 + 3*25,
            e.bounds.y + margin_y,
            aw,
            ah
        }
        if !s.command_palette.is_open {
            if hovering(repeat_btn) {
                og.draw_rect_ex(repeat_btn, LIGHT_GRAY, DEFAULT_RADIUS)
            }
            if clicked(repeat_btn) do handle_repeat_pressed()
        }

        if s.playback_mode == .Repeat_Queue {
            og.draw_texture(s.asset.repeat_queue_icon_texture, repeat_btn)
        } else if s.playback_mode == .Repeat_One {
            og.draw_texture(s.asset.repeat_one_icon_texture, repeat_btn)
        } else {
            og.draw_texture(s.asset.repeat_icon_texture, repeat_btn)
        }
    }

    // Progress bar
    {
        pb := s.player_controls_panel.progress_bar
        og.draw_rect_ex(pb, LIGHT_GRAY, {10,10,10,10})

        cursor: f32 = 0
        ma.sound_get_cursor_in_seconds(s.ma_sound, &cursor)

        dot_x := cursor * pb.w / s.ma_sound_length_in_seconds
        dot := og.Rect{pb.x + dot_x - 5, pb.y - (5-1.5), 10, 10}
        og.draw_rect_ex({pb.x, pb.y, dot_x - 5, pb.h}, ACCENT_COLOR, {10,10,10,10})
        og.draw_rect_ex(dot, ACCENT_COLOR, {10,10,10,10})

        // time
        if s.currently_playing_track != nil {
            // Current track progress
            current_min := i32(cursor) / 60
            current_sec := i32(cursor) % 60
            og.draw_text(
                fmt.tprintf("%d:%02d", current_min, current_sec),
                {pb.x - 45, pb.y - (s.default_font.line_height / 2)},
                TEXT_COLOR,
                &s.default_font)

            // Total track time
            min := i32(s.ma_sound_length_in_seconds) / 60
            sec := i32(s.ma_sound_length_in_seconds) % 60
            og.draw_text(
                fmt.tprintf("%d:%02d", min, sec),
                {pb.x + pb.w + 10, pb.y - (s.default_font.line_height / 2)},
                TEXT_COLOR,
                &s.default_font)

            if clicked({pb.x, pb.y-7, pb.w, pb.h+15}) {
                handle_track_seek({s.input.mx, s.input.my})
            }
        }
    }

    draw_currently_playing_track()
}

draw_track_list :: proc() {
    scissor_start(
        i32(s.list_view.bounds.x),
        i32(s.list_view.bounds.y),
        i32(s.list_view.bounds.w),
        i32(s.list_view.bounds.h))
    {

        pos_y : f32 = s.list_view.bounds.y
        album_track_count: i32

        // Handle scrolling
        if hovering(s.list_view.bounds) && !s.command_palette.is_open {
            if s.input.scroll_down {
                last_row := s.list_view.data[len(s.list_view.data)-1]
                actual_y := get_list_view_row_actual_y(last_row)
                if actual_y > s.list_view.bounds.h {
                    s.list_view.scroll_offset_idx += SCROLL_INCREMENT
                    s.list_view.scroll_offset_in_px = s.list_view.scroll_offset_idx * LIST_VIEW_ROW_HEIGHT
                } else {
                    // Reached the end
                }
            }
            if s.input.scroll_up {
                res := s.list_view.scroll_offset_idx - SCROLL_INCREMENT
                if res >= 0 {
                    s.list_view.scroll_offset_idx -= SCROLL_INCREMENT
                    s.list_view.scroll_offset_in_px = s.list_view.scroll_offset_idx * LIST_VIEW_ROW_HEIGHT
                } else {
                    s.list_view.scroll_offset_idx = 0
                    s.list_view.scroll_offset_in_px = s.list_view.scroll_offset_idx * LIST_VIEW_ROW_HEIGHT
                }
            }
        }

        og.text_batch_begin(&s.default_font)
        {
            for row, i in s.list_view.data[s.list_view.scroll_offset_idx:] {
                pos_y = get_list_view_row_actual_y(row)
                if pos_y > s.list_view.bounds.h do break

                // Draw album title row
                if row.type == .Album {
                    album_track_count = 0
                    album := s.albums[row.album_idx]

                    text_y := ((row.bounds.h - s.default_font.line_height) / 2) + pos_y
                    start_x := row.bounds.x + 10

                    og.text_batch_add(&s.default_font, album.title, {start_x, text_y}, ACCENT_COLOR)

                    line_x := start_x + album.title_length_px + 5
                    og.draw_rect_ex({line_x, pos_y + row.bounds.h / 2, f32(s.window_width) - line_x - PADDING_RIGHT, 2}, LIGHT_GRAY)

                    // Draw album cover
                    if cover_texture, found := get_album_cover_texture(row.album_idx); found {
                        og.draw_texture(cover_texture, {start_x, pos_y + 30, ALBUM_COVER_ART_SIZE, ALBUM_COVER_ART_SIZE})
                    }
                }

                // Draw track row
                if row.type == .Track {
                    album_track_count += 1
                    color := album_track_count % 2 == 0 ? BG_COLOR : LESS_DARK_GRAY
                    og.draw_rect_ex({row.bounds.x, pos_y, row.bounds.w-PADDING_RIGHT, row.bounds.h}, color, DEFAULT_RADIUS)

                    // center text relative to row bounds
                    text_y := ((row.bounds.h - s.default_font.line_height) / 2) + pos_y
                    text_x := row.bounds.x + 10

                    // Highlight currently playing track
                    text_color := TEXT_COLOR
                    if row.track == s.currently_playing_track {
                        text_color = og.ORANGE
                    }

                    b := og.Rect{row.bounds.x, pos_y, row.bounds.w-PADDING_RIGHT, row.bounds.h}

                    if !s.command_palette.is_open {
                        if hovering(b) {
                            og.draw_rect_ex(b, og.ORANGE, DEFAULT_RADIUS)
                            text_color = og.BLACK
                        }

                        if clicked(b) {
                            if ok := play_selected_track(row.track); ok {
                                s.rebuild_track_queue = true
                            }
                        }
                    }

                    // TODO: if text is longer than the provided max_width then draw text with three dots in the end
                    og.text_batch_add(&s.default_font, row.track.title, {text_x, text_y}, text_color, 450)
                    og.text_batch_add(&s.default_font, row.track.artist, {text_x + 500, text_y}, text_color, 450)
                    og.text_batch_add(&s.default_font, row.track.album_title, {text_x + 1000, text_y}, text_color, 450)
                }
            }
        }
        og.text_batch_draw(&s.default_font)

    }
    scissor_end()
}

// TODO: animate text if it does not fit?
draw_currently_playing_track :: proc() {
    if s.currently_playing_track == nil do return

    bounds := s.player_controls_panel.currently_playing_bounds
    scissor_start(i32(bounds.x), i32(bounds.y), i32(bounds.w), i32(bounds.h))
    {
        cover_texture, found := get_album_cover_texture(s.currently_playing_track.album_idx)
        if found {
            og.draw_texture(cover_texture, {bounds.x, bounds.y, 100, 100})
        }

        og.text_batch_begin(&s.default_font)
        {
            text_x := bounds.x + 110
            center_y := center_text_y(bounds)

            og.text_batch_add(&s.default_font, s.currently_playing_track.title, {text_x, center_y - 20}, TEXT_COLOR)
            og.text_batch_add(&s.default_font, s.currently_playing_track.artist, {text_x, center_y}, TEXT_COLOR)
            og.text_batch_add(&s.default_font, s.currently_playing_track.album_title, {text_x, center_y + 20}, TEXT_COLOR)
        }
        og.text_batch_draw(&s.default_font)

    }
    scissor_end()
}

draw_command_palette :: proc() {
    element := s.command_palette

    // Draw the border
    border_width : f32 = 1
    bg := og.Rect{
        f32(element.bounds.x-border_width),
        f32(element.bounds.y-border_width),
        f32(element.bounds.w+(2*border_width)),
        f32(element.bounds.h+(2*border_width))
    }
    og.draw_rect_ex(bg, TEXT_COLOR, {10, 10, 10, 10})
    og.draw_rect_ex(element.bounds, BG_COLOR, {10, 10, 10, 10})

    // Content
    scissor_start(
        i32(element.bounds.x),
        i32(element.bounds.y),
        i32(element.bounds.w),
        i32(element.bounds.h))
    {
        text_input := og.Rect{
            element.bounds.x,
            element.bounds.y,
            element.bounds.w,
            40
        }

        // Bottom line
        og.draw_rect_ex({
            text_input.x,
            text_input.y + text_input.h,
            text_input.w,
            LINE_THICKNESS
        }, TEXT_COLOR)

        og.draw_texture(
            s.asset.search_icon_texture,
            {
                text_input.x + 10,
                text_input.y + 10,
                20, 20
            })

        text_x := text_input.x + 40
        text_y := center_text_y(text_input)
        if len(s.command_palette.input) == 0 {
            // Placeholder
            og.draw_text("Search artists and albums", {text_x, text_y}, LIGHT_GRAY, &s.default_font)
        } else {
            temp_str := utf8.runes_to_string(s.command_palette.input[:], context.temp_allocator)
            og.draw_text(temp_str, {text_x, text_y}, TEXT_COLOR, &s.default_font)
        }

        // Cursor
        {
            // Calculate cursor position
            cursor_x := text_x
            for r, i in s.command_palette.input {
                if s.command_palette.cursor_pos_in_input == i32(i) {
                    break
                }

                if glyph, ok := og.get_glyph(&s.default_font, r); ok {
                    cursor_x += glyph.advance
                }

            }
            cursor := og.Rect{
                cursor_x,
                text_input.y + 10,
                2,
                20
            }
            og.draw_rect_ex(cursor, TEXT_COLOR)
        }

        // Draw search results
        {
            h :: 50
            padding_left :: 10

            pos_y := s.command_palette.bounds.y + 45 // 40 is text input height
            for r in s.command_palette.search_results {
                row := og.Rect{
                    s.command_palette.bounds.x + 10,
                    pos_y,
                    s.command_palette.bounds.w - 20,
                    h
                }
                //og.draw_rect_ex(row, og.ORANGE, DEFAULT_RADIUS)

                // Line
                og.draw_rect_ex(
                    {row.x+5, row.y+row.h-1, row.w-10, 1},
                    LESS_DARK_GRAY)

                text_x := row.x + padding_left
                text_y := center_text_y(row)

                if hovering(row) {
                    og.draw_rect_ex(row, LESS_DARK_GRAY, DEFAULT_RADIUS)
                }

                if r.type == .Artist {
                    if clicked(row) {
                        // TODO
                        fmt.println("Selected: ", r.artist)
                    }

                    og.draw_texture(
                        s.asset.user_icon_texture,
                        {row.x + padding_left, text_y - 2, 20, 20}, 
                        LIGHT_GRAY)

                    og.draw_text(
                        "ARTIST",
                        {text_x + 30, text_y},
                        LIGHT_GRAY, 
                        &s.default_font)

                    og.draw_texture(
                        s.asset.angle_right_icon_texture,
                        {text_x + 85, text_y, 20, 18},
                        LIGHT_GRAY)
                }

                og.draw_text(
                    r.artist.name,
                    {row.x + 120, text_y},
                    TEXT_COLOR, 
                    &s.default_font)

                og.draw_text(
                    fmt.tprintfln("%f", r.similarity),
                    {row.x + row.w - 50, text_y},
                    LIGHT_GRAY, 
                    &s.default_font)

                pos_y += h
            }
        }
    }
    scissor_end()

}

// gl.Scissor reads 0 coors from bottom left, this filps them to top left.
// Pair with `scissor_end()`
@(private = "file")
scissor_start :: proc(x, y, w, h: i32) {
    gl_y := s.window_height - (y + h)
    gl.Scissor(x, gl_y, w, h)
}

@(private = "file")
scissor_end :: proc() {
    gl.Scissor(0, 0, s.window_width, s.window_height);
}


@(private = "file")
center_text_y :: proc(b: og.Rect) -> f32 {
    return ((b.h - s.default_font.line_height) / 2) + b.y
}

@(private = "file")
draw_header_button :: proc(btn: Button) {
    btn_color := BG_COLOR
    text_color := TEXT_COLOR

    if btn.is_active {
        text_color = og.ORANGE
    }

    og.draw_rect_ex(btn.bounds, btn_color, {5,5,0,0})

    text_y := center_text_y(btn.bounds)
    text_x := btn.bounds.x + (btn.bounds.w/2 - btn.text.width/2)
    og.draw_text(btn.text.value, {text_x, text_y}, text_color, btn.text.font)
}

