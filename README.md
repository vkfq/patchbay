# PATCHBAY

Motion-first iOS 26 app (SwiftUI · Metal · Core Haptics). Open source, MIT.

- Design and engineering analysis: [Documentation/01-Technical-Analysis-and-Plan.md](Documentation/01-Technical-Analysis-and-Plan.md)
- Current milestone: **M0 (setup)**, then **M1 (Motion Playground, PATCHBAY LAB / 001)**

## Layout

```
Apps/
  Patchbay/        distributed app (empty until M1 delivers its components)
  PatchbayLab/     Motion Playground, internal tool, never shipped
Packages/
  PatchbayKit/     every module as its own target:
    PBFoundation     MotionClock, frame metrics
    PBMotion         spring physics, gestures, choreography
    PBHaptics        Core Haptics engine
    PBRender         Metal: shaders, DotField particles, FX overlay
    PBDesignSystem   tokens, themes, components
    PBDomain         models and events (no UI)
    PBInfrastructure networking, discovery, persistence
project.yml        XcodeGen spec (the .xcodeproj is generated, not committed)
```

## Building

Development runs on GitHub Actions macOS runners (`.github/workflows/ci.yml`):
every push to `main` and every pull request generates the project, runs the
PatchbayKit tests on an iOS 26 simulator, and builds both apps.

On a Mac with Xcode 26:

```sh
brew install xcodegen
xcodegen generate
open Patchbay.xcodeproj
```

Haptics, ProMotion (120 Hz) and Metal performance can only be validated on a
physical iPhone; the simulator covers layout and logic only.
