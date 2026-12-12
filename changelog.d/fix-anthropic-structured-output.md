### Fixed

- The AI photo scan works with the newest Claude models, such as
  `claude-sonnet-5-5` and `claude-opus-5-5`, set in
  `INVENTARIO_RUN_AI_VISION_ANTHROPIC_MODEL`. Inventario forced the model to
  answer through its extraction tool, and these models refuse a forced tool,
  so every scan failed as unavailable. The request now lets the model choose
  the tool and asks it to use it; an answer without the tool call still fails
  the scan. The default model stays `claude-sonnet-4-6`
  ([#3170](https://github.com/denisvmedia/inventario/issues/3170)).
