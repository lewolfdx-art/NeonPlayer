package com.neonplayer.app

import com.ryanheise.audioservice.AudioServiceActivity

// AudioServiceActivity keeps the Flutter engine shared with the background
// playback service, so music continues with the screen off.
class MainActivity : AudioServiceActivity()
