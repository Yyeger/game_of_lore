# Game Of Lore

A multi-species Game of Life with an LLM historian and LLM-driven species evolution.
Classical B/S rules run the simulation at speed; a local Ollama model narrates events
and crossbreeds new species when allied neighbors meet.

![Game Of Lore running in the terminal](<Pasted image.png>)

## Requirements

- Elixir 1.19 / OTP 27
- [Ollama](https://ollama.com) running locally on `:11434`
- A small instruct model pulled, e.g. `ollama pull qwen3.5:2b`

## Run

```bash
mix deps.get
OLLAMA_MODEL=qwen3.5:2b iex -S mix
```

The grid renders in your terminal. Chronicle lines appear every ~8s in grey;
new species appear in magenta. Cap is 8 species total.

## Architecture

- `LifeAi.Grid` — GenServer, ticks the board. Pure step function, no LLM in the hot path.
- `LifeAi.Species` — Agent holding genomes (B/S rules + diplomacy + glyph/color).
- `LifeAi.Genome` — data-only species "physics"; safe to mutate from LLM output.
- `LifeAi.Ollama` — `Req` client for `/api/generate` (with JSON format mode).
- `LifeAi.Narrator` — periodically snapshots the grid, asks the LLM for one sentence.
- `LifeAi.Crossbreeder` — on allied-pair contact, asks the LLM for a child genome.
- `LifeAi.Renderer` — ANSI pretty-printer.

## Env

- `OLLAMA_URL` — default `http://localhost:11434`
- `OLLAMA_MODEL` — default `qwen3.5:2b`
