package main

import "core:fmt"
import sdl "vendor:sdl3"
import ma "vendor:miniaudio"

handle_key_down :: proc(e: sdl.Event) {
    s.context_menu.is_open = false

    if s.command_palette.is_open {
        if e.key.key == sdl.K_ESCAPE {
            s.command_palette.is_open = false
        }
        return
    }

    mod := e.key.mod
    key := e.key.key
    fmt.println(mod, key)

    // Main view if command palette is not open
    if !s.command_palette.is_open {
        if sdl.KMOD_LCTRL <= mod && key == sdl.K_P { // Open command palette
            s.command_palette.is_open = true
        }
    }
}

handle_mouse_scroll :: proc(event: sdl.Event) {
    x, y := event.wheel.mouse_x, event.wheel.mouse_y
    up := event.wheel.y == 1
    down := event.wheel.y == -1

    // Mouse is in track list view
    if sdl.PointInRectFloat({x, y}, s.list_view.bounds) {
        if down && len(s.list_view.data) > 0 {
            last_row := s.list_view.data[len(s.list_view.data)-1]
            actual_y := get_list_view_row_actual_y(last_row)
            if actual_y < s.list_view.bounds.h {
                fmt.println("end of list view")
                return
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
}

handle_mouse_motion :: proc(event: sdl.Event) {
    cursor_set := sdl.SetCursor(sdl.GetDefaultCursor())
    assert(cursor_set, string(sdl.GetError()))
    s.list_view.hovered_row_idx = nil

    if sdl.PointInRectFloat({event.button.x, event.button.y}, s.list_view.bounds) {
        if idx, ok := get_row_under_cursor({event.button.x, event.button.y}); ok {
            s.list_view.hovered_row_idx = idx
        }
    }

    if sdl.PointInRectFloat({event.button.x, event.button.y}, s.sidebar.resize_trigger_bounds) {
        //cursor_set = sdl.SetCursor(ew_resize_cursor)
        assert(cursor_set, string(sdl.GetError()))
    }

    if event.motion.state == sdl.BUTTON_LMASK && event.motion.x >= 0 {
        element := s.current_resizing_element

        if panel, ok := element.(^Sidebar); ok {
            panel.bounds.w = event.motion.x
            panel.resize_trigger_bounds.x = event.motion.x
            layout_compute(false, event.type)
        }
    }
}

handle_mouse_click :: proc(event: sdl.Event) {
    if event.button.button == sdl.BUTTON_LEFT {
        // Close the context menu
        if s.context_menu.is_open {
            s.context_menu.is_open = false
        }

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

        // Handle sidebar mouse click
        if sdl.PointInRectFloat({event.button.x, event.button.y}, s.sidebar.bounds) {
            if sdl.PointInRectFloat({event.button.x, event.button.y}, s.sidebar.library_button.bounds) {
                handle_library_btn_pressed()
                return
            }

            handle_artist_selected({event.button.x, event.button.y})
        }

        // When mouse in player controls panel
        if sdl.PointInRectFloat({event.button.x, event.button.y}, s.player_controls_panel.bounds) {
            ctrl := s.player_controls_panel

            if sdl.PointInRectFloat({event.button.x, event.button.y}, ctrl.play_pause_btn) {
                handle_play_pause()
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
        }
    }

    if event.button.button == sdl.BUTTON_RIGHT {
        if sdl.PointInRectFloat({event.button.x, event.button.y}, s.list_view.bounds) {
            if row_idx, ok := get_row_under_cursor({event.button.x, event.button.y}); ok {
                s.context_menu.bounds.x = event.button.x
                s.context_menu.bounds.y = event.button.y
                s.context_menu.is_open = true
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
    fmt.println("rebuild")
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
    next_track, ok := get_next_track_in_queue()
    if !ok {
        return
    }
    play_selected_track(next_track)
}

handle_library_btn_pressed :: proc() {
    s.selected_artist_idx = nil
    s.list_view.rebuild_rows = true
}

handle_input_events :: proc(event: sdl.Event) {
    #partial switch event.type {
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
