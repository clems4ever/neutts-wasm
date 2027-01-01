# neutts-wasm

[NeuTTS](https://github.com/neuphonic/neutts) text-to-speech running in the browser, in WebAssembly.

## Use

1. Download `neutts-wasm.tar.gz` from the [latest release](https://github.com/clems4ever/neutts-wasm/releases/latest) and extract it.
2. Put `neutts-backbone-q8_0.gguf` and `neutts-decoder-q8_0.gguf` from [neuphonic/neutts-mini-1](https://huggingface.co/neuphonic/neutts-mini-1) in `models/`.
3. Run `python3 serve.py` and open http://localhost:8000.

## Build

```sh
docker build -o dist .
```

## License

Apache 2.0 for this repository.
The release contains NeuTTS code and voices, which are under the [NeuTTS Open License](https://github.com/neuphonic/neutts/blob/main/LICENSE) (included as `LICENSE-NEUTTS`), like the model files.
