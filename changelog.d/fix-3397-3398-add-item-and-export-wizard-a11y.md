### Fixed

- Screen readers read an error of the **Add item** dialog with its field
  instead of announcing it as an alert. Leaving an empty field no longer
  interrupts the next one, and when **Continue**, **Add item** or
  **Save changes** finds a field to fix, the focus goes to the first such
  field and its error is read with it
  ([#3397](https://github.com/denisvmedia/inventario/issues/3397)).
- A step change in the **Add item** dialog and the **New export** wizard is
  announced. **Continue**, **Next**, **Back** and the step bar put the focus
  on the line that names the new step, such as "Step 2 of 5 — Purchase", and
  Tab goes on into the step. The **New export** step list is named in the
  interface language and marks the current step
  ([#3398](https://github.com/denisvmedia/inventario/issues/3398)).
