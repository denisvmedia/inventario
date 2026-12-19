// Command generate-placeholders draws the animated GIFs that the API serves
// while a thumbnail is still being generated:
// go/assets/placeholders/generating_small.gif and generating_medium.gif.
//
// Run it from the repository root and commit the GIFs it writes:
//
//	go run ./cmd/generate-placeholders/main.go
//
// An optional argument names another output directory. The output is
// deterministic, so an unchanged generator rewrites the same bytes.
//
// The frontend draws the placeholder over the bg-muted thumbnail slot, which
// is light in the light theme and dark in the dark one. So the background is
// transparent and the dots are one mid gray with about 3.6:1 contrast against
// both slot colors. A second, lighter or darker tone would vanish against one
// of them, so the half of the ring that trails the turn has smaller dots
// instead of paler ones. GIF transparency is 1-bit: an anti-aliased edge
// would be blended against one fixed color and leave a fringe on the other
// theme, so a pixel is either a dot or transparent. Every frame is disposed to
// the transparent background, so a frame does not show the dots of the one
// before it.
package main

import (
	"fmt"
	"image"
	"image/color"
	"image/gif"
	"math"
	"os"
	"path/filepath"
)

const (
	frames   = 12 // animation frames per turn
	delay    = 8  // delay between frames, in 1/100 s
	numDots  = 8  // dots on the ring
	substeps = 4  // samples per pixel side when deciding whether a pixel is inside a dot
)

// placeholderPalette has the transparent background at index 0 (the encoder
// marks the first color with zero alpha as transparent) and the dot color at
// index 1. #7a7a7a contrasts about 3.65:1 with the light bg-muted (#f0ece7)
// and 3.68:1 with the dark one (#28211d).
var placeholderPalette = color.Palette{
	color.RGBA{},
	color.RGBA{R: 0x7a, G: 0x7a, B: 0x7a, A: 0xff},
}

// placeholder describes one GIF. The dot radii are picked for the pixel shape
// they give with the half-coverage rule of drawDot: 1.5 is a 3x3 square, 2.3
// a round dot 5 pixels across and 3.2 a round dot 7 pixels across.
type placeholder struct {
	name       string
	size       int     // width and height in pixels
	ringRadius float64 // distance of the dot centers from the image center
	leadRadius float64 // dots in the half of the ring that leads the turn
	tailRadius float64 // dots in the half that trails it
}

var placeholders = []placeholder{
	{name: "generating_small.gif", size: 150, ringRadius: 18, leadRadius: 2.3, tailRadius: 1.5},
	{name: "generating_medium.gif", size: 300, ringRadius: 24, leadRadius: 3.2, tailRadius: 2.3},
}

func main() {
	outputDir := filepath.Join("go", "assets", "placeholders")
	if len(os.Args) > 1 {
		outputDir = os.Args[1]
	}
	if err := os.MkdirAll(outputDir, 0o755); err != nil {
		fmt.Fprintf(os.Stderr, "Error creating directory: %v\n", err)
		os.Exit(1)
	}

	for _, p := range placeholders {
		filename := filepath.Join(outputDir, p.name)
		if err := writePlaceholder(p, filename); err != nil {
			fmt.Fprintf(os.Stderr, "Error creating %s: %v\n", filename, err)
			os.Exit(1)
		}
		fmt.Printf("Created %s (%dx%d, %d frames)\n", filename, p.size, p.size, frames)
	}
}

func writePlaceholder(p placeholder, filename string) error {
	anim := &gif.GIF{
		Config: image.Config{
			ColorModel: placeholderPalette,
			Width:      p.size,
			Height:     p.size,
		},
		BackgroundIndex: 0,
		LoopCount:       0, // loop forever
	}

	center := float64(p.size) / 2
	for frame := range frames {
		img := image.NewPaletted(image.Rect(0, 0, p.size, p.size), placeholderPalette)
		rotation := float64(frame) * 2 * math.Pi / frames

		// Dot k sits k steps behind the clockwise turn (y grows downward).
		for k := range numDots {
			angle := rotation - float64(k)*2*math.Pi/numDots
			radius := p.leadRadius
			if k >= numDots/2 {
				radius = p.tailRadius
			}
			x := pixelCenter(center + p.ringRadius*math.Cos(angle))
			y := pixelCenter(center + p.ringRadius*math.Sin(angle))
			drawDot(img, x, y, radius, 1)
		}

		anim.Image = append(anim.Image, img)
		anim.Delay = append(anim.Delay, delay)
		anim.Disposal = append(anim.Disposal, gif.DisposalBackground)
	}

	file, err := os.Create(filename)
	if err != nil {
		return err
	}
	if err := gif.EncodeAll(file, anim); err != nil {
		_ = file.Close()
		return err
	}
	return file.Close()
}

// pixelCenter moves a coordinate to the center of its pixel, so every dot of
// one radius has the same symmetric shape wherever it sits on the ring.
func pixelCenter(v float64) float64 {
	return math.Floor(v) + 0.5
}

// drawDot sets every pixel that is at least half inside the circle to
// colorIndex, which gives a hard-edged dot without a blended fringe.
func drawDot(img *image.Paletted, cx, cy, radius float64, colorIndex uint8) {
	bounds := img.Bounds()
	minX := max(int(math.Floor(cx-radius)), bounds.Min.X)
	maxX := min(int(math.Ceil(cx+radius)), bounds.Max.X-1)
	minY := max(int(math.Floor(cy-radius)), bounds.Min.Y)
	maxY := min(int(math.Ceil(cy+radius)), bounds.Max.Y-1)

	for y := minY; y <= maxY; y++ {
		for x := minX; x <= maxX; x++ {
			inside := 0
			for sy := range substeps {
				for sx := range substeps {
					dx := float64(x) + (float64(sx)+0.5)/substeps - cx
					dy := float64(y) + (float64(sy)+0.5)/substeps - cy
					if dx*dx+dy*dy <= radius*radius {
						inside++
					}
				}
			}
			if 2*inside >= substeps*substeps {
				img.SetColorIndex(x, y, colorIndex)
			}
		}
	}
}
