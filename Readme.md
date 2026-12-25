# OpenSuperWhisper

OpenSuperWhisper is a macOS application that provides real-time audio transcription using the Whisper model. It offers a seamless way to record and transcribe audio with customizable settings and keyboard shortcuts.

This is a personal version of [Starmel/OpenSuperWhisper](https://github.com/Starmel/OpenSuperWhisper). It adds an optional [Gemini rewrite](#gemini-rewrite) of dictations and a script to [update the installed app](#updating-the-installed-app).

<p align="center">
<img src="docs/image.png" width="400" /> <img src="docs/image_indicator.png" width="400" />
</p>

## Features

- 🎙️ Real-time audio recording and transcription
- 🧠 Two transcription engines: [Whisper](https://github.com/ggerganov/whisper.cpp) and [Parakeet](https://github.com/AntinomyCollective/FluidAudio) — download models directly from the app
- ⌨️ Global keyboard shortcuts — key combination or single modifier key (e.g. Left ⌘, Right ⌥, Fn)
- 🖱️ Mouse button trigger — bind the middle or an extra (thumb) mouse button to start/stop recording
- ✊ Hold-to-record mode — hold the shortcut, modifier key or mouse button to record, release to stop
- 📁 Drag & drop audio files for transcription with queue processing
- 🎤 Microphone selection — switch between built-in, external, Bluetooth and iPhone (Apple Continuity) mics from the menu bar
- 🌍 Support for multiple languages with auto-detection
- ✨ Optional Gemini rewrite — hold ⌘ together with the single modifier key to get a polite, professional version of the dictation. Only the text of those dictations is sent to Google
- 🇯🇵🇨🇳🇰🇷 Asian language autocorrect ([autocorrect](https://github.com/huacnlee/autocorrect))

## Installation

Build this version from source: follow [Building locally](#building-locally), then run `./update_local.sh`.

Homebrew (`brew install opensuperwhisper`) and the [original releases page](https://github.com/Starmel/OpenSuperWhisper/releases) install the original app, without the Gemini rewrite.

## Requirements

- macOS (Apple Silicon/ARM64)

## Support

If you encounter any issues or have questions, please:
1. Check the existing issues in the repository
2. Create a new issue with detailed information about your problem
3. Include system information and logs when reporting bugs

## Gemini rewrite

Turns a dictation into a clear, polite and professional version before it is pasted. The language and the meaning stay the same.

### Set it up

1. Create an API key in [Google AI Studio](https://aistudio.google.com/apikey).
2. Open Settings → Shortcuts and choose a Single Modifier Key as the recording trigger, for example Right ⌥ Option. The rewrite does not work with key combinations or mouse buttons.
3. In the same tab, under Gemini Rewrite, turn on "Rewrite with Gemini", paste the key and click Save.

### Use it

| To get | Do this |
|---|---|
| The normal transcription | Dictate with the trigger key alone |
| The Gemini rewrite | Press ⌘ Command together with the trigger key when you start the dictation |

If the trigger itself is a ⌘ Command key, use ⌥ Option instead of ⌘ Command.

Only the text of these dictations is sent to Google, never the audio. On the free tier Google uses it to improve its products, so do not use this mode for confidential text. If Gemini fails, the original text is pasted. Rewritten entries have a ✨ button in the history that shows the original.

### Change the API key

1. Copy the key, for example with `printf %s "$GEMINI_API_KEY" | pbcopy`.
2. Open Settings → Shortcuts → Gemini Rewrite and turn on "Rewrite with Gemini".
3. Paste the key and click Save. It replaces the old key and is stored in the macOS Keychain, not in the code.

"Remove" deletes the saved key. Without a saved key the app uses the `GEMINI_API_KEY` environment variable, which it can only see when it is started from a terminal.

### Change the models

The model is not fixed: you can enter any Gemini text model that your key can use through the `generateContent` API. The IDs are in [Google's model list](https://ai.google.dev/gemini-api/docs/models).

Open Settings → Shortcuts → Gemini Rewrite and type the exact model ID. It applies from the next dictation, no rebuild needed.

| Setting | Default |
|---|---|
| Model under 30 words | `gemini-3.1-flash-lite` |
| Model for longer text | `gemini-3.5-flash-lite` |

- Prefer fast models. The app waits 8 to 30 seconds, depending on the text length, and then pastes the original text.
- An empty field uses the default. "Model not found" means the ID is wrong or the model was retired.
- Google shuts down `gemini-3.1-flash-lite` on May 7, 2027. Use `gemini-3.5-flash-lite` instead.
- The defaults and the 30-word limit are `defaultShortTextModel`, `defaultLongTextModel` and `longTextWordCount` in `OpenSuperWhisper/Utils/GeminiRewriter.swift`. Changing them needs a rebuild.

### Change the prompt

1. Edit `instructions` in `OpenSuperWhisper/Utils/GeminiRewriter.swift`. Keep the rules that say to return only the rewritten text and never to answer the dictation, otherwise Gemini may reply to it.
2. Run `./update_local.sh`.

## Updating the installed app

After any code change, run this in the project folder:

    ./update_local.sh

It builds the Release version, signs it, backs up the history database, replaces `/Applications/OpenSuperWhisper.app` and restarts the app. History, settings and the Gemini key are kept. If the build or signing fails, the installed app is not touched.

- It needs Xcode, the tools from [Building locally](#building-locally) and an Apple Development certificate (Xcode → Settings → Accounts). To use another certificate: `CODE_SIGN_IDENTITY="<name or hash>" ./update_local.sh`.
- Do not run it in the middle of a dictation, because it closes the app.
- The build log is `build/update_local.log`.
- The backup is `~/Library/Application Support/ru.starmel.OpenSuperWhisper/recordings.backup.sqlite`. It holds the text, not the audio, and only the latest one is kept.
- If the shortcut stops working after changing the certificate, macOS still has the permissions of the old one. Clear them, then allow the app again in System Settings → Privacy & Security:

      tccutil reset Accessibility ru.starmel.OpenSuperWhisper
      tccutil reset ListenEvent ru.starmel.OpenSuperWhisper

- Do not run `brew install opensuperwhisper`. It installs the original version without these changes.

## Building locally

To build locally, you'll need:

    git clone git@github.com:nirajNijju/OpenSuperWhisper.git
    cd OpenSuperWhisper
    git submodule update --init --recursive
    brew install cmake libomp rust ruby
    gem install xcpretty
    ./run.sh build

To build and update the app in `/Applications`, see [Updating the installed app](#updating-the-installed-app).

In case of problems, consult `.github/workflows/build.yml` which is our CI workflow
where the app gets built automatically on GitHub's CI.

## Contributing

Contributions are welcome! Please feel free to submit pull requests or create issues for bugs and feature requests.

### Contribution TODO list

- [ ] Streaming transcription
- [ ] Custom dictionary / keyword boosting ([#19](https://github.com/Starmel/OpenSuperWhisper/issues/19))
- [ ] Intel macOS compatibility ([#15](https://github.com/Starmel/OpenSuperWhisper/issues/15))
- [ ] Agent mode ([#14](https://github.com/Starmel/OpenSuperWhisper/issues/14))
- [x] Background app ([#8](https://github.com/Starmel/OpenSuperWhisper/issues/8))
- [x] Support long-press single key audio recording ([#18](https://github.com/Starmel/OpenSuperWhisper/issues/18))

## License

OpenSuperWhisper is licensed under the MIT License. See the [LICENSE](LICENSE) file for details.

## Whisper Models

You can download Whisper model files (`.bin`) from the [Whisper.cpp Hugging Face repository](https://huggingface.co/ggerganov/whisper.cpp/tree/main). Place the downloaded `.bin` files in the app's models directory. On first launch, the app will attempt to copy a default model automatically, but you can add more models manually.

### Hebrew (ivrit.ai)

For Hebrew transcription, download the **"Turbo V3 Hebrew"** model from Settings → Model. It is [ivrit.ai](https://www.ivrit.ai/)'s Hebrew fine-tune of `whisper-large-v3-turbo` ([whisper-large-v3-turbo-ggml](https://huggingface.co/ivrit-ai/whisper-large-v3-turbo-ggml)) — the same base model as the other "Turbo V3" entries, but tuned for Hebrew. Selecting it automatically sets the input language to Hebrew, which these models require to be set explicitly.
