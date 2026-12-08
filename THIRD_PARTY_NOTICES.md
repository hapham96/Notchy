# Third-party notices

Some pieces in `Sources/Notchy/Theme.swift` (PixelSegments, PixelShape, the pixel glyph rows, `NSImage.pixelated`, and the Pixel/Cassette palettes) are adapted from Roost — https://github.com/letoan1/notch-app — under the MIT License:

```
MIT License

Copyright (c) 2026 letoan1 and Roost contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

-------------------------------------------------------------------------------
Third-party components

The MIT License above covers Roost's own code. The following parts are NOT
covered by it and keep their own licenses:

- ArcFace face recognition model (w600k_mbf, from InsightFace), located in
  Packages/FaceUnlockKit/Sources/FaceUnlockKit/Resources/ArcFaceModel.
  NON-COMMERCIAL RESEARCH USE ONLY. You may not use this model, or Roost
  builds that include it, for commercial purposes. To ship Roost
  commercially, remove the face unlock feature or replace the model with one
  whose license allows commercial use.
  See Packages/FaceUnlockKit/NOTICE.md and Packages/FaceUnlockKit/LICENSES/.
- FaceUnlockKit code adapted from Glance (MIT) and SkyLightWindow (MIT).
  See Packages/FaceUnlockKit/LICENSES/.
- mediaremote-adapter (BSD 3-Clause), in Vendor/MediaRemoteAdapter.
  See Vendor/MediaRemoteAdapter/LICENSE.
- VT323 font (SIL Open Font License 1.1). See Resources/OFL-VT323.txt.
```
