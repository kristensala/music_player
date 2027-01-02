package main

import sdl "vendor:sdl3"
import ma "vendor:miniaudio"
import og "ogui"

handle_input_events :: proc(event: sdl.Event) {
    #partial switch event.type {
    case .TEXT_INPUT:
        handle_text_input(event)
        break
    case .KEY_DOWN:
        handle_key_down(event)
        break
    case .MOUSE_WHEEL:
        s.ui_manager.scroll_up = event.wheel.y == 1
        s.ui_manager.scroll_down = event.wheel.y == -1
        break
    case .MOUSE_BUTTON_DOWN:
        handle_mouse_click(event)
        break
    case .MOUSE_BUTTON_UP:
        if event.button.button == sdl.BUTTON_LEFT {
            s.ui_manager.lmb_released = true
        }

        break
    case .MOUSE_MOTION:
        break
    }

    mouse_state := sdl.GetMouseState(&s.ui_manager.mx, &s.ui_manager.my)
    s.ui_manager.lmb_held = mouse_state == sdl.BUTTON_LMASK
}


@(private = "file")
handle_text_input :: proc(e: sdl.Event) {
    input := string(e.text.text)
    if s.command_palette.is_open && len(input) > 0 {
        // @note: rune(input[0]) works only for ASCII 
        inject_at(&s.command_palette.input, s.command_palette.cursor_pos_in_input, rune(input[0]))
        s.command_palette.cursor_pos_in_input += 1

        search()
    }
}

@(private = "file")
handle_key_down :: proc(e: sdl.Event) {
    s.context_menu.is_open = false

    // Handle command palette input
    if s.command_palette.is_open {
        if e.key.key == sdl.K_ESCAPE {
            s.command_palette.is_open = false

            s.command_palette.cursor_pos_in_input = 0
            clear(&s.command_palette.input)
            clear(&s.command_palette.search_results)
        }
        if e.key.key == sdl.K_BACKSPACE {
            if s.command_palette.cursor_pos_in_input > 0 {
                ordered_remove(&s.command_palette.input, s.command_palette.cursor_pos_in_input-1)
                s.command_palette.cursor_pos_in_input -= 1
                search()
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

@(private = "file")
handle_mouse_click :: proc(event: sdl.Event) {
    s.ui_manager.press_x = event.button.x
    s.ui_manager.press_y = event.button.y

    if event.button.button == sdl.BUTTON_LEFT {
        s.ui_manager.lmb_pressed = true

        // Close the context menu
        if s.context_menu.is_open {
            s.context_menu.is_open = false
        }
    }

    if event.button.button == sdl.BUTTON_RIGHT {
        s.ui_manager.rmb_pressed = true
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

handle_track_seek :: proc(mouse: sdl.FPoint) {
    if s.ma_sound == nil && s.currently_playing_track == nil do return

    // X relative to progress bar position
    x := mouse.x - s.player_controls_panel.progress_bar.x
    cursor := x / (s.player_controls_panel.progress_bar.w / s.ma_sound_length_in_seconds)
    ma.sound_seek_to_second(s.ma_sound, cursor)
}


hovering :: proc(rect: og.Rect) -> bool {
    return sdl.PointInRectFloat({s.ui_manager.mx, s.ui_manager.my}, rect)
}

// Detects left click
clicked :: proc(rect: og.Rect) -> bool {
    return sdl.PointInRectFloat({s.ui_manager.mx, s.ui_manager.my}, rect) && s.ui_manager.lmb_pressed
}

right_clicked :: proc(rect: og.Rect) -> bool {
    return sdl.PointInRectFloat({s.ui_manager.mx, s.ui_manager.my}, rect) && s.ui_manager.rmb_pressed
}


