package assets_test

import (
	"bytes"
	"image"
	"image/color"
	"image/gif"
	"math"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/assets"
)

// The placeholders are drawn by cmd/generate-placeholders at the repository
// root; regenerate them there rather than editing the GIFs.
var placeholderFiles = []string{"generating_small.gif", "generating_medium.gif"}

// mutedBackgrounds are the bg-muted tokens of frontend/src/index.css, the
// color of the thumbnail slot behind the placeholder, in sRGB:
// oklch(0.945 0.008 70) in the light theme and oklch(0.255 0.012 55) in the
// dark one.
var mutedBackgrounds = map[string]color.RGBA{
	"light": {R: 0xf0, G: 0xec, B: 0xe7, A: 0xff},
	"dark":  {R: 0x28, G: 0x21, B: 0x1d, A: 0xff},
}

// TestPlaceholders_BackgroundIsTransparent keeps the GIFs from bringing a
// background of their own: a baked-in light square glared on the dark theme.
// Each frame must also be disposed to the background, or its transparent
// pixels would show the dots of the frame before it.
func TestPlaceholders_BackgroundIsTransparent(t *testing.T) {
	for _, filename := range placeholderFiles {
		t.Run(filename, func(t *testing.T) {
			c := qt.New(t)
			anim := decodePlaceholder(c, filename)

			for i, frame := range anim.Image {
				b := frame.Bounds()
				corners := []image.Point{
					b.Min,
					{X: b.Max.X - 1, Y: b.Min.Y},
					{X: b.Min.X, Y: b.Max.Y - 1},
					{X: b.Max.X - 1, Y: b.Max.Y - 1},
				}
				for _, p := range corners {
					_, _, _, alpha := frame.Palette[frame.ColorIndexAt(p.X, p.Y)].RGBA()
					c.Assert(alpha, qt.Equals, uint32(0), qt.Commentf("frame %d, pixel %v", i, p))
				}
				c.Assert(anim.Disposal[i], qt.Equals, byte(gif.DisposalBackground), qt.Commentf("frame %d", i))
			}
		})
	}
}

// TestPlaceholders_DotsReadOnBothThemes requires every visible color to have
// at least 3:1 contrast (the WCAG minimum for graphics) against the slot in
// both themes, which rules out a light anti-aliasing fringe and a second,
// paler tone that disappears on one of them.
func TestPlaceholders_DotsReadOnBothThemes(t *testing.T) {
	for _, filename := range placeholderFiles {
		t.Run(filename, func(t *testing.T) {
			c := qt.New(t)
			anim := decodePlaceholder(c, filename)

			for i, frame := range anim.Image {
				colors := opaqueColors(frame)
				c.Assert(colors, qt.Not(qt.HasLen), 0, qt.Commentf("frame %d draws nothing", i))
				for _, col := range colors {
					for theme, bg := range mutedBackgrounds {
						ratio := contrastRatio(col, bg)
						c.Assert(ratio >= 3, qt.IsTrue,
							qt.Commentf("frame %d: %v on the %s bg-muted has contrast %.2f", i, col, theme, ratio))
					}
				}
			}
		})
	}
}

func decodePlaceholder(c *qt.C, filename string) *gif.GIF {
	data, err := assets.GetPlaceholderFile(filename)
	c.Assert(err, qt.IsNil)
	anim, err := gif.DecodeAll(bytes.NewReader(data))
	c.Assert(err, qt.IsNil)
	c.Assert(anim.Image, qt.Not(qt.HasLen), 0)
	return anim
}

// opaqueColors returns the distinct palette colors with nonzero alpha that
// the frame uses.
func opaqueColors(frame *image.Paletted) []color.Color {
	used := map[uint8]bool{}
	for _, idx := range frame.Pix {
		used[idx] = true
	}
	var colors []color.Color
	for idx := range used {
		col := frame.Palette[idx]
		if _, _, _, alpha := col.RGBA(); alpha != 0 {
			colors = append(colors, col)
		}
	}
	return colors
}

// contrastRatio is the WCAG 2 contrast ratio of two opaque colors.
func contrastRatio(a, b color.Color) float64 {
	la, lb := relativeLuminance(a), relativeLuminance(b)
	return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
}

func relativeLuminance(col color.Color) float64 {
	linear := func(v uint32) float64 {
		s := float64(v) / 0xffff
		if s <= 0.04045 {
			return s / 12.92
		}
		return math.Pow((s+0.055)/1.055, 2.4)
	}
	r, g, b, _ := col.RGBA()
	return 0.2126*linear(r) + 0.7152*linear(g) + 0.0722*linear(b)
}
