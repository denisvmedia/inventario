### Fixed

- The Android apps say "The server has a problem. Try again later." when the
  server answers with an error of its own, such as 500 or 503. Before, they
  asked to check whether the address belongs to an Inventario server
  ([#3522](https://github.com/denisvmedia/inventario/pull/3522)).
