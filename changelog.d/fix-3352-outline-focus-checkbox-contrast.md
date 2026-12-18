### Fixed

- In dark mode the label of an outline button stays readable on hover: it
  turns light, 14.04:1 on a card instead of 1.29:1, and red delete buttons
  stay red. On a selected row of the file list the keyboard focus ring and
  a checked checkbox take the row's dark text color, so they stand out on
  the amber highlight: the focus ring was 1.01:1 in dark mode and 2.04:1 in
  light mode, and the checkbox 1.75:1 in dark mode; both are now 8.02:1 or
  more ([#3352](https://github.com/denisvmedia/inventario/issues/3352)).
