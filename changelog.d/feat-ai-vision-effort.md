### Added

- An AI photo scan provider can set an effort: how hard the model works on
  a scan. A tenant's provider takes it on the back office's **AI** tab, the
  server's provider from `INVENTARIO_RUN_AI_VISION_EFFORT` (Helm
  `aivision.effort`). Anthropic takes `low`, `medium`, `high`, `xhigh` and
  `max` (`output_config.effort`); OpenAI takes `minimal`, `low`, `medium`
  and `high` (`reasoning_effort`, reasoning models only). Empty, the
  default, leaves the model's own default. Higher levels think longer and
  spend more output tokens
  ([#3169](https://github.com/denisvmedia/inventario/issues/3169)).
