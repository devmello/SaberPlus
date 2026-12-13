# Saber math recognition server

A small HTTP server that turns a PNG of handwritten math into LaTeX, for
Saber's "Convert math" action. It runs on your own computer (written for a
Mac, but it also runs on Windows and Linux). Saber only talks to it after you
enter its URL in Settings.

`server.py` itself uses only the Python standard library. Pick one engine:

| Engine      | What it is                                   | License    | Install                               |
|-------------|----------------------------------------------|------------|---------------------------------------|
| `texteller` | TexTeller 0.3B formula OCR (default)         | Apache-2.0 | `requirements-texteller.txt`          |
| `ollama`    | Any local vision model served by Ollama      | per model  | Ollama app + `ollama pull <model>`    |
| `pix2tex`   | LaTeX-OCR, small, weak on handwriting        | MIT        | `requirements-pix2tex.txt`            |
| `mock`      | Always returns `\frac{a}{b}` (for testing)   | –          | nothing                               |

## Run it on a Mac

TexTeller needs Python 3.10+, and the Python that ships with macOS is older,
so use [uv](https://docs.astral.sh/uv/) (or Homebrew's `python@3.12`):

```sh
brew install uv
cd scripts/math_server
uv venv --python 3.12
source .venv/bin/activate
uv pip install -r requirements-texteller.txt

# Pick a token and keep it: you'll type it into Saber's settings.
export SABER_MATH_TOKEN="$(openssl rand -hex 16)"
echo "$SABER_MATH_TOKEN"

python server.py --engine texteller
```

The first start downloads the model (about 1.2 GB) and the first request is
slower than the rest. The log prints the URL to enter in Saber, e.g.
`Server URL for Saber: http://192.168.1.20:8765`.

- macOS asks whether Python may accept incoming connections: allow it.
- `--device mps` tries the Apple GPU. It's untested; the default uses the CPU.
- To start it again later: `cd scripts/math_server && source .venv/bin/activate && python server.py`.

### Using a local vision model instead

```sh
# Install Ollama from https://ollama.com, then:
ollama pull qwen2.5vl:7b
python server.py --engine ollama --ollama-model qwen2.5vl:7b
```

Vision models read messy layouts and matrices better, but they're slower and
sometimes "fix" the math instead of transcribing it. The prompt tells them
not to; check the result in Saber's preview before inserting.

## Check it works

```sh
curl -s -H "Authorization: Bearer $SABER_MATH_TOKEN" http://localhost:8765/v1/health
curl -s -H "Authorization: Bearer $SABER_MATH_TOKEN" -H "Content-Type: image/png" \
     --data-binary @some_equation.png http://localhost:8765/v1/recognize
```

## API

| Request | Response |
|---|---|
| `GET /v1/health` | `{"ok": true, "api": 1, "engine": "texteller"}` |
| `POST /v1/recognize`, body = PNG bytes, `Content-Type: image/png` | `{"latex": "\\frac{a}{b}", "confidence": null, "engine": "texteller", "elapsed_ms": 812}` |
| any error | `{"error": "<code>", "message": "..."}`, HTTP 400/401/404/413/415/500 |

An empty `latex` means nothing was recognized. `confidence` is `null` unless
an engine reports one; none of the bundled engines do. Images are limited to
8 MB. One request is recognized at a time.

## Security

- Traffic is plain HTTP, so anyone on the same network could read the images
  and results. Use it on a network you trust.
- Without a token, anyone on your network can use the server.
- To use it away from home without opening ports, put both devices on
  [Tailscale](https://tailscale.com) and run `tailscale serve 8765` on the Mac:
  Saber then uses the `https://<mac>.<tailnet>.ts.net` URL it prints.
