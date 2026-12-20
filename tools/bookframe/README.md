# Book frame pipeline

Generates `src/views/bookframe.lua`: the 3D book frame drawn behind the cover on
the book page, as an 8-bit grayscale PNG with the front cover face flattened to
white.

## Steps

`render.py` builds the book in Blender (boards, rounded spine shell, page slabs),
places a perspective camera, and renders two 1200x1592 passes with Cycles:

- pass A: the whole book, with the front cover face in flat key green
- pass B: only the cover face, white on black, used as an exact matte

`post.py` then:

- keys the face out using pass B as the matte and un-premultiplies the green
- draws a soft drop shadow from the book silhouette over paper white
- downsamples 4x with premultiplied alpha to 300x398
- measures the enclosed cover hole and the spine centerline
- builds the dark-mode variant by keeping the rendered book pixels and
  inverting the background/shadow layer, with a black cover window
- writes `W`, `H`, `WINDOW`, `SPINE`, `SPINE_SLOPE`, `LTR`, `RTL` (mirrored),
  `DARK_LTR` and `DARK_RTL` into `src/views/bookframe.lua`

Everything is opaque and the cover face is paper white, so the frame is drawn
first and the cover image is painted over the face afterwards.

## Usage

```sh
blender -b --factory-startup --python tools/bookframe/render.py -- .scratch/frame/render
.venv/bin/python tools/bookframe/post.py .scratch/frame/render
make check shots flows
```

Do not edit `src/views/bookframe.lua` by hand; regenerate it. The pose is
tunable at the top of `render.py` (`YAW`, `PITCH`), the book dimensions just
below it, and the shadow in `post.py`.

This pipeline is optional tooling: it needs Blender 4.x, which the devcontainer
does not install. Nothing in `make check` depends on it; only regenerate the
frame when you want to change the book's look.
