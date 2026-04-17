defmodule LifeAi.Ollama do
  @moduledoc """
  Thin HTTP client for a local Ollama server. Non-streaming `/api/generate`
  with optional JSON output format. Single entry point so we can swap,
  throttle, or fake it in tests.
  """

  require Logger

  @default_base "http://localhost:11434"
  @default_model "qwen3.5:2b"
  @timeout_ms 60_000

  def generate(prompt, opts \\ []) do
    base = Keyword.get(opts, :base, System.get_env("OLLAMA_URL", @default_base))
    model = Keyword.get(opts, :model, System.get_env("OLLAMA_MODEL", @default_model))
    format = Keyword.get(opts, :format)
    system = Keyword.get(opts, :system)

    body =
      %{
        model: model,
        prompt: prompt,
        stream: false,
        think: Keyword.get(opts, :think, false),
        keep_alive: "10m",
        options: %{temperature: Keyword.get(opts, :temperature, 0.8)}
      }
      |> maybe_put(:format, format)
      |> maybe_put(:system, system)

    case Req.post(base <> "/api/generate", json: body, receive_timeout: @timeout_ms) do
      {:ok, %{status: 200, body: %{"response" => text}}} ->
        {:ok, strip_thinking(text)}

      {:ok, %{status: status, body: body}} ->
        Logger.warning("ollama #{status}: #{inspect(body)}")
        {:error, {:http, status}}

      {:error, reason} ->
        Logger.warning("ollama transport error: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc "Ask for JSON output and attempt to decode it."
  def generate_json(prompt, opts \\ []) do
    with {:ok, text} <- generate(prompt, Keyword.put(opts, :format, "json")),
         {:ok, data} <- Jason.decode(text) do
      {:ok, data}
    else
      {:error, %Jason.DecodeError{} = e} ->
        Logger.warning("ollama JSON decode failed: #{inspect(e)}")
        {:error, :bad_json}

      other ->
        other
    end
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  # Strip <think>...</think> blocks in case the server ignores think: false.
  defp strip_thinking(text) do
    text
    |> String.replace(~r/<think>.*?<\/think>/s, "")
    |> String.trim()
  end
end
