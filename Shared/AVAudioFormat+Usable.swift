import AVFoundation

extension AVAudioFormat {
    /// Whether this format can be handed to `AVAudioEngine.connect` or
    /// `installTap`.
    ///
    /// `outputNode.outputFormat(forBus: 0)` reports 0 Hz / 0 channels
    /// whenever no output hardware is available — while the app is in the
    /// background, during an audio-route change, or before the audio
    /// session is active. Connecting with that format raises an
    /// NSException ("required condition is false:
    /// IsFormatSampleRateAndChannelCountValid(format)") that no Swift
    /// `try` can catch, so the app aborts. That was the Ridgeshot 1.3.5 App Store
    /// crash in `AudioManager.buildSFXPool` on an iPad (Tri-Add shares the code): an
    /// `AVAudioEngineConfigurationChange` fired while the app was
    /// backgrounded and the SFX pool was rebuilt against the empty format.
    var isUsableForConnection: Bool {
        sampleRate > 0 && channelCount > 0
    }
}
