# Native Gaussian blur

The parser requirements cover the model. This document covers rendering.
The blur path handles one blur on a path-based shape.
Other supported shape filters use `SVGFilterGraph` independently.
An unsupported chain containing a positive blur keeps the original paint.

## Decisions

- Apply one local Gaussian blur to a path-based shape.
- Combine fill and stroke before filtering the source.
- Accept one or two nonnegative deviations in user units.
- A zero on one axis preserves the rows or columns on that axis.
- Use transparent edges and the source graphic as input.
- Respect the default or explicit bounding-box filter region.
- Preserve zero deviation and unfiltered siblings.
- An empty filter produces no output. A zero-deviation blur passes its input through.
- Keep exact comparisons separate from behavior tests.
- Keep unsupported group, edge-mode and input combinations on their existing fallback.

## Scenarios

- Parse the gallery source → filter f resolves to (5, 5).
- Zero deviation → same pixels as no filter.
- A zero and a positive deviation → soften only the positive axis.
- Gallery σ=5 → both axes soften at 1× and 2×.
- Gallery background → distant pixels keep their original color.
- Row 346 → σ=2 spreads more alpha than σ=1.
- Double the viewBox scale → blur width doubles approximately.
- Filter a stroked shape → no sharp stroke remains.
- Narrow the filter region → no output beyond that region.
- Unsupported filter chain → preserve existing fallback.
- Repeat each capture → identical decoded pixels.
- Any Chromium difference → keep strict comparison red.

## Verification

Run the SVGGaussianBlurTests suite at 1× and 2×.
Compare the gallery and row 346 with frozen Chromium images.
Use `Verification/check --blur` for repeated, original-position checks on six shapes at both scales.
Row 115 uses an empty filter and a zero-deviation blur.
Track the empty filter separately from positive blur.

## Pixel comparison

- Solid, axis-aligned original paints use [three box filters](https://www.w3.org/TR/filter-effects-1/#feGaussianBlurElement) per active axis. The default is premultiplied linear RGB. A primitive requesting sRGB skips the transfer.
- Use device-space windows and normalize once per axis.
- Round with a 32-bit reciprocal and a half-divisor bias.
- Calculate corner coverage before linearizing opaque rounded fills.
- Ignore empty filter padding beyond [three standard deviations](https://github.com/google/skia/blob/afe8b760ada5128164f9826866b4381a3463df41/src/effects/imagefilters/SkBlurImageFilter.cpp#L64-L69) when subdividing corners.
- Use this coverage only for integral device bounds and equal integral radii.
- Expand the visible clip by three standard deviations before dividing a rounded source into curves.
- Subdivide in [padded layer coordinates](https://github.com/google/skia/blob/afe8b760ada5128164f9826866b4381a3463df41/src/core/SkCanvas.cpp#L985-L1004). Split [clipped quadratics at horizontal extrema](https://github.com/google/skia/blob/afe8b760ada5128164f9826866b4381a3463df41/src/core/SkEdgeClipper.cpp#L226-L242) before converting to the sampling grid.
- Preserve Core Graphics coverage for strokes, fractional corners and other curves.
- Normalize the inverse transfer at white before compositing.
- Use the immediately preceding opaque rectangle only when it fully covers the visible output.
- Preserve transparency when the backdrop is partial, obscured or unknown.
- For complex paints, rotations, template colors or unsupported raster sizes, equal deviations can fall back to a Canvas blur. Unequal deviations in this fallback keep the source sharp.
- Bound the CPU path to 2,097,152 pixels, 8,192 per side and window widths from 2 through 254.

### Additional scenarios

- Row 346 → compare both alpha ramps and corner rounding exactly.
- Gallery → compare straight-edge RGB samples at both scales.
- Partial or obscured background → preserve visible content and transparency.
- Translated path at half opacity → preserve position and opacity.
- Curved edges → count every differing pixel, including one-level errors.
- Gallery σ=5 → match blue samples across the upper left corner.
- Gallery σ=4 → match red samples across the lower right corner.
- Offset 18 × 14 rectangle → change only its four 7 × 7 corners.
- Fractional, elliptical or truncated corners → preserve the source raster.
- Clipped output → preserve blur from neighboring pixels outside the visible clip.

### Browser coordinates

The gallery browser images are crops from larger sheets. A source may cross a compositor tile boundary. Run the independent [original-position diagnostic](../../Verification/README.md#original-position-diagnostic) to compare the same regions at 1× and 2×. The ordinary comparison still draws the public view in its own coordinate system. The two measurements use the same frozen reference pixels.

The renderer receives its clip and transform from the drawing context. Only the diagnostic knows the browser sheet geometry. The six-shape sweep includes the two gallery inputs in their original slots. It validates those four crops directly against the frozen PNGs and compares the remaining positions to separate, repeated browser renders.

### Rendering references

The comparison target is Chromium's software renderer.
Its numerical approximations are implementation choices beyond the SVG specification.

- [Skia conic subdivision](https://github.com/google/skia/blob/afe8b760ada5128164f9826866b4381a3463df41/src/core/SkGeometry.cpp), [edge sampling](https://github.com/google/skia/blob/afe8b760ada5128164f9826866b4381a3463df41/src/core/SkAnalyticEdge.cpp) and [coverage](https://github.com/google/skia/blob/afe8b760ada5128164f9826866b4381a3463df41/src/core/SkScan_AAAPath.cpp)
- [Three-box passes](https://github.com/google/skia/blob/afe8b760ada5128164f9826866b4381a3463df41/src/core/SkBlurEngine.cpp) and [scaled division](https://github.com/google/skia/blob/afe8b760ada5128164f9826866b4381a3463df41/src/core/SkVx.h)
- [Raster transfer approximations](https://github.com/google/skia/blob/afe8b760ada5128164f9826866b4381a3463df41/src/opts/SkRasterPipeline_opts.h) and [white normalization](https://github.com/google/skia/blob/afe8b760ada5128164f9826866b4381a3463df41/modules/skcms/skcms.cc)
