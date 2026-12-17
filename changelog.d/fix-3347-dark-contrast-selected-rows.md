### Fixed

- A selected row of the file list keeps its title, attachment, date, size,
  tags and category readable on the amber highlight: all of them take the
  row's dark text, where the muted details were 1.28:1 in dark mode and
  3.76:1 in light mode. In dark mode a selected file in the Attach existing
  picker takes a lighter tint, so its details stay readable; the text and
  icons of a borderless (ghost) button turn light on hover instead of dark,
  6.42:1 instead of 2.82:1, and red delete buttons stay red; and the exclude
  mark of the tag filter takes a darker red, so its white icon reaches 5.99:1
  instead of 2.89:1
  ([#3347](https://github.com/denisvmedia/inventario/issues/3347)).
