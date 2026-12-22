# Build EHKOAI from source

Use 64-bit Windows PowerShell 5.1 on Windows with .NET Framework 4.8 and the WebView2 runtime. Open PowerShell in the checkout and run the following commands.

~~~powershell
.\restore.ps1
.\test.ps1
.\build.ps1 -Installer
~~~

Restore verifies the pinned WebView2 SDK, llama.cpp runtime and Qwen model using SHA-256. The model download is about 2.5 GB. For a compile-only check, use `restore.ps1 -BuildOnly` followed by `build.ps1` without the installer switch. Tests use synthetic inputs and make no paid API calls.

The desktop executable and unsigned installer are built in the checkout root. See [release instructions](../release/README.md) for signing. Keep keys, settings, chat history, binaries and model weights outside version control. The repository includes public application identifiers used by the Discord and Twitch clients and the public Chrome extension key.

To update an existing checkout, run `git pull --ff-only`, restore dependencies if needed, run the tests and build again. Run the new installer to update the installed copy.

## Model and runtime

- [Qwen3-4B-Instruct-2507](https://huggingface.co/Qwen/Qwen3-4B-Instruct-2507) with [Unsloth Q4_K_M GGUF](https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/tree/a06e946bb6b655725eafa393f4a9745d460374c9)
- [llama.cpp Windows CPU x64 b13520](https://github.com/ggml-org/llama.cpp/releases/tag/b13520)
- Model SHA-256 3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597
- Runtime ZIP SHA-256 b6725c483c63f6250de49a08eda64c672fdc040c9f6fbbb1bd6cfff0c9a8448a
