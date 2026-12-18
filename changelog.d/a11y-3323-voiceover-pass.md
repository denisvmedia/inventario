### Fixed

- With VoiceOver in Safari, a save started with VO+Space no longer leaves the
  focus nowhere. The focus goes back to the button when the save ends, as it
  does for Enter, or, when the button goes away, the heading of the page
  takes it: on
  the **Edit profile** page, in the **Add location** and bulk **Tags**
  dialogs, and after creating a group or an export
  ([#3323](https://github.com/denisvmedia/inventario/issues/3323)).
- VoiceOver names the file picker on the **Files** step of the **Add item**
  dialog, no longer meets the profile photo's **Upload photo** button twice in
  a row on the **Edit profile** page, and no longer calls the empty
  description of a restore invalid before anything is typed in it
  ([#3323](https://github.com/denisvmedia/inventario/issues/3323)).
