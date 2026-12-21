package mpris

import "../sdbus"

SERVICE_NAME :: "org.mpris.MediaPlayer2.music_player"
OBJECT_PATH :: "/org/mpris/MediaPlayer2"
ROOT_IFACE :: "org.mpris.MediaPlayer2"
PLAYER_IFACE :: "org.mpris.MediaPlayer2.Player"

init :: proc(bus: sdbus.Bus) {
    
}

quit :: proc() {
}
