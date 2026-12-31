package main

import "core:fmt"
import sdl "vendor:sdl3"
import ma "vendor:miniaudio"

SCROLL_INCREMENT :: 5

handle_text_input :: proc(e: sdl.Event) {
    input := string(e.text.text)
    if s.command_palette.is_open && len(input) > 0 {
        // @note: rune(input[0]) works only for ASCII 
        inject_at(&s.command_palette.input, s.command_palette.cursor_pos_in_input, rune(input[0]))
        s.command_palette.cursor_pos_in_input += 1
    }
}

handle_key_down :: proc(e: sdl.Event) {
    s.context_menu.is_open = false

    if s.command_palette.is_open {
        if e.key.key == sdl.K_ESCAPE {
            s.command_palette.is_open = false

            s.command_palette.cursor_pos_in_input = 0
            clear(&s.command_palette.input)
        }
        if e.key.key == sdl.K_BACKSPACE {
            if s.command_palette.cursor_pos_in_input > 0 {
                ordered_remove(&s.command_palette.input, s.command_palette.cursor_pos_in_input-1)
                s.command_palette.cursor_pos_in_input -= 1
            }
        }

        // Move cursor with arrow keys
        if e.key.key == sdl.K_LEFT {
            if s.command_palette.cursor_pos_in_input > 0 {
                s.command_palette.cursor_pos_in_input -= 1
            }
        }
        if e.key.key == sdl.K_RIGHT {
            if s.command_palette.cursor_pos_in_input < i32(len(s.command_palette.input)) {
                s.command_palette.cursor_pos_in_input += 1
            }
        }
        return
    }

    mod := e.key.mod
    key := e.key.key

    // Main view if command palette is not open
    if !s.command_palette.is_open {
        if sdl.KMOD_LCTRL <= mod && key == sdl.K_P { // Open command palette
            s.command_palette.is_open = true
        }

        if key == sdl.K_SPACE {
            handle_play_pause()
        }
    }
}

handle_mouse_scroll :: proc(event: sdl.Event) {
    x, y := event.wheel.mouse_x, event.wheel.mouse_y
    up := event.wheel.y == 1
    down := event.wheel.y == -1

    if !s.command_palette.is_open {
        // Mouse is in track list view
        if sdl.PointInRectFloat({x, y}, s.list_view.bounds) {
            if down && len(s.list_view.data) > 0 {
                last_row := s.list_view.data[len(s.list_view.data)-1]
                actual_y := get_list_view_row_actual_y(last_row)
                if actual_y < s.list_view.bounds.h {
                    fmt.println("end of list view")
                    return
                }

                s.list_view.scroll_offset_idx += SCROLL_INCREMENT
                s.list_view.scroll_offset_in_px = s.list_view.scroll_offset_idx * LIST_VIEW_ROW_HEIGHT
            }

            if up && len(s.list_view.data) > 0 {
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
    }
}

handle_mouse_motion :: proc(event: sdl.Event) {
    cursor_set := sdl.SetCursor(sdl.GetDefaultCursor())
    assert(cursor_set, string(sdl.GetError()))
    s.list_view.hovered_row_idx = nil
    s.sidebar.hovering_resize_trigger = false
    s.player_controls_panel.hovering_button = nil

    if !s.command_palette.is_open {
        if sdl.PointInRectFloat({event.button.x, event.button.y}, s.list_view.bounds) {
            if idx, ok := get_row_under_cursor({event.button.x, event.button.y}); ok {
                s.list_view.hovered_row_idx = idx
            }
        }

        if sdl.PointInRectFloat({event.button.x, event.button.y}, s.sidebar.resize_trigger_bounds) {
            s.sidebar.hovering_resize_trigger = true
            //cursor_set = sdl.SetCursor(ew_resize_cursor)
            //assert(cursor_set, string(sdl.GetError()))
        }
        if sdl.PointInRectFloat({event.button.x, event.button.y}, s.player_controls_panel.bounds) {
            ctrl := s.player_controls_panel

            if sdl.PointInRectFloat({event.button.x, event.button.y}, ctrl.play_pause_btn) {
                s.player_controls_panel.hovering_button = .Play_Pause
            }

            if sdl.PointInRectFloat({event.button.x, event.button.y}, ctrl.previous_track_btn) {
                s.player_controls_panel.hovering_button = .Prev
            }

            if sdl.PointInRectFloat({event.button.x, event.button.y}, ctrl.next_track_btn) {
                s.player_controls_panel.hovering_button = .Next
            }

            if sdl.PointInRectFloat({event.button.x, event.button.y}, ctrl.shuffle_btn) {
                s.player_controls_panel.hovering_button = .Shuffle
            }

            if sdl.PointInRectFloat({event.button.x, event.button.y}, ctrl.repeat_btn) {
                s.player_controls_panel.hovering_button = .Repeat
            }
        }

        if event.motion.state == sdl.BUTTON_LMASK && event.motion.x >= 0 {
            element := s.current_resizing_element

            if panel, ok := element.(^Sidebar); ok {
                if event.motion.x > 200 {
                    panel.bounds.w = event.motion.x
                    panel.resize_trigger_bounds.x = event.motion.x

                    layout_compute(false, event.type)
                }
            }
        }
    }
}

handle_mouse_click :: proc(event: sdl.Event) {
    if event.button.button == sdl.BUTTON_LEFT {
        // Close the context menu
        if s.context_menu.is_open {
            s.context_menu.is_open = false
        }

        if !s.command_palette.is_open {
            if sdl.PointInRectFloat({event.button.x, event.button.y}, s.sidebar.resize_trigger_bounds) {
                s.current_resizing_element = &s.sidebar
                return
            }

            // When resizing make sure to not select an artist or a track
            if sdl.PointInRectFloat({event.button.x, event.button.y}, s.list_view.bounds) {
                if row_idx, ok := get_row_under_cursor({event.button.x, event.button.y}); ok {
                    handle_track_selected(row_idx)
                    return
                }
            }

            if sdl.PointInRectFloat({event.button.x, event.button.y}, s.window_header.library_button.bounds) {
                handle_library_btn_pressed()
                return
            }

            if sdl.PointInRectFloat({event.button.x, event.button.y}, s.window_header.playlist_button.bounds) {
                handle_playlist_btn_pressed()
                return
            }

            // Handle sidebar mouse click
            if sdl.PointInRectFloat({event.button.x, event.button.y}, s.sidebar.bounds) {
                // TODO: add the list inside of a artist_list_view bounds
                handle_artist_selected({event.button.x, event.button.y})
            }

            // When mouse in player controls panel
            if sdl.PointInRectFloat({event.button.x, event.button.y}, s.player_controls_panel.bounds) {
                ctrl := s.player_controls_panel

                if sdl.PointInRectFloat({event.button.x, event.button.y}, ctrl.play_pause_btn) {
                    handle_play_pause()
                }

                if sdl.PointInRectFloat({event.button.x, event.button.y}, ctrl.previous_track_btn) {
                    handle_prev_track()
                }

                if sdl.PointInRectFloat({event.button.x, event.button.y}, ctrl.next_track_btn) {
                    handle_next_track()
                }

                if sdl.PointInRectFloat({event.button.x, event.button.y}, ctrl.shuffle_btn) {
                    handle_shuffle_pressed()
                }

                if sdl.PointInRectFloat({event.button.x, event.button.y}, ctrl.repeat_btn) {
                    handle_repeat_pressed()
                }

                // @note(ksala): increase the clickable area
                if sdl.PointInRectFloat({event.button.x, event.button.y}, 
                    {ctrl.progress_bar.x, ctrl.progress_bar.y, ctrl.progress_bar.w, ctrl.progress_bar.h + 10 }) 
                {
                    handle_track_seek({event.button.x, event.button.y})
                }
            }
        }
    }

    if event.button.button == sdl.BUTTON_RIGHT {
        if !s.command_palette.is_open {
            if sdl.PointInRectFloat({event.button.x, event.button.y}, s.list_view.bounds) {
                if row_idx, ok := get_row_under_cursor({event.button.x, event.button.y}); ok {
                    s.context_menu.bounds.x = event.button.x
                    s.context_menu.bounds.y = event.button.y
                    s.context_menu.is_open = true
                }
            }
        }
    }
}

handle_track_selected :: proc(row_idx: i32) {
    selected_track := s.list_view.data[row_idx+s.list_view.scroll_offset_idx].track
    if ok := play_selected_track(selected_track); ok {
        s.rebuild_track_queue = true
    }
}

handle_artist_selected :: proc(point: sdl.FPoint) {
    artist_idx, select, expand := get_artist_under_cursor(point)
    if artist_idx == -1 do return

    fmt.println(s.artists[artist_idx].artist_name, select, expand)

    if select {
        s.selected_artist_idx = artist_idx
        s.list_view.rebuild_rows = true
    }
    if expand {
        // TODO
    }
}

handle_play_pause :: proc() {
    if s.audio_state == .Playing {
        stop_response := ma.sound_stop(s.ma_sound)
        if stop_response == .SUCCESS {
            s.audio_state = .Paused
        } else {
            //log.errorf("ma.sound_stop failed: %v", stop_response)
        }
    } else if s.audio_state == .Paused && s.ma_sound != nil {
        start_response := ma.sound_start(s.ma_sound)
        if start_response == .SUCCESS {
            s.audio_state = .Playing
        } else {
            //log.errorf("ma.sound_start failed: %v", start_response)
        }
    }
}

handle_repeat_pressed :: proc() {
    if s.playback_mode == .Normal {
        s.playback_mode = .Repeat_Queue
    } else if s.playback_mode == .Repeat_Queue {
        s.playback_mode = .Repeat_One
    } else {
        s.playback_mode = .Normal
    }
}

handle_shuffle_pressed :: proc() {
    s.is_track_queue_shuffeled = !s.is_track_queue_shuffeled
    s.rebuild_track_queue = true
}

handle_next_track :: proc() {
    if s.ma_sound == nil && s.currently_playing_track == nil do return

    pos, ok := s.current_position_in_track_queue.?
    if !ok {
        if ok = find_and_set_current_position_in_queue(); !ok do return
    }

    pos, ok = s.current_position_in_track_queue.?
    assert(ok)

    next_idx := pos + 1
    is_last := next_idx > i32(len(s.track_queue)) - 1 
    if s.playback_mode == .Repeat_Queue && is_last {
        next_idx = 0
    } else if is_last {
        return
    }

    next_track := s.track_queue[next_idx]
    assert(next_track != nil)

    if play_selected_track(next_track) {
        s.current_position_in_track_queue = next_idx
    }
}

handle_prev_track :: proc() {
    if s.ma_sound == nil && s.currently_playing_track == nil do return

    pos, ok := s.current_position_in_track_queue.?
    if !ok {
        if ok = find_and_set_current_position_in_queue(); !ok do return
    }

    pos, ok = s.current_position_in_track_queue.?
    assert(ok)

    is_first := pos == 0
    prev_idx := pos - 1

    if is_first && s.playback_mode == .Repeat_Queue {
        prev_idx = i32(len(s.track_queue)) - 1
    } else if is_first {
        return
    }

    prev_track := s.track_queue[prev_idx]
    assert(prev_track != nil)

    if play_selected_track(prev_track) {
        s.current_position_in_track_queue = prev_idx
    }
}

handle_library_btn_pressed :: proc() {
    s.window_header.library_button.is_active = true
    s.window_header.playlist_button.is_active = false
    //s.selected_artist_idx = 0
    //s.list_view.rebuild_rows = true
}

handle_playlist_btn_pressed :: proc() {
    s.window_header.playlist_button.is_active = true
    s.window_header.library_button.is_active = false
}

handle_track_seek :: proc(mouse: sdl.FPoint) {
    if s.ma_sound == nil && s.currently_playing_track == nil do return

    // X relative to progress bar position
    x := mouse.x - s.player_controls_panel.progress_bar.x
    cursor := x / (s.player_controls_panel.progress_bar.w / s.ma_sound_length_in_seconds)
    ma.sound_seek_to_second(s.ma_sound, cursor)
}

handle_input_events :: proc(event: sdl.Event) {
    #partial switch event.type {
    case .TEXT_INPUT:
        handle_text_input(event)
        break
    case .KEY_DOWN:
        handle_key_down(event)
        break
    case .MOUSE_WHEEL:
        handle_mouse_scroll(event)
        break
    case .MOUSE_BUTTON_DOWN:
        handle_mouse_click(event)
        break
    case .MOUSE_BUTTON_UP:
        s.current_resizing_element = nil
        break
    case .MOUSE_MOTION:
        handle_mouse_motion(event)
        break
    }
}

