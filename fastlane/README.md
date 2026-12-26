fastlane documentation
----

# Installation

Make sure you have the latest version of the Xcode command line tools installed:

```sh
xcode-select --install
```

For _fastlane_ installation instructions, see [Installing _fastlane_](https://docs.fastlane.tools/#installing-fastlane)

# Available Actions

### preflight

```sh
[bundle exec] fastlane preflight
```

Check the project is ready for a release build. Builds and uploads nothing

### bump

```sh
[bundle exec] fastlane bump
```

Raise the build number in pubspec.yaml. Pass version:1.0.8 to set the version name too

----


## iOS

### ios status

```sh
[bundle exec] fastlane ios status
```

Read-only check that the App Store Connect key works. Prints the newest uploaded build

### ios build

```sh
[bundle exec] fastlane ios build
```

Build a signed App Store IPA. Uploads nothing. Pass archive:true when you will upload it by hand, e.g. with Transporter

### ios beta

```sh
[bundle exec] fastlane ios beta
```

Build and upload to TestFlight. Options: groups:"QA,Friends" notes:"What to test" external:true

### ios distribute

```sh
[bundle exec] fastlane ios distribute
```

Send an uploaded build to external testers. Options: version:"1.0.15" build:26 groups:"Group" notes:"What to test"

### ios screenshots

```sh
[bundle exec] fastlane ios screenshots
```

Replace the App Store screenshots with the PNGs in store/screenshots/ios-6.9. Submits nothing

### ios review

```sh
[bundle exec] fastlane ios review
```

Read-only: where each recent App Store version stands (live, waiting for review, being edited)

### ios withdraw

```sh
[bundle exec] fastlane ios withdraw
```

Take the version that is waiting for App Store review out of review, so a newer one can be submitted. Changes nothing that is live

### ios notes

```sh
[bundle exec] fastlane ios notes
```

Set the App Store What's New text of the current pubspec version from store/ios/whats-new.txt. Creates the version if there is none to edit. Submits nothing

### ios submit

```sh
[bundle exec] fastlane ios submit
```

Submit the uploaded build of the current pubspec version for App Store review. Listing text and screenshots are left as they are. Pass release:true to go live as soon as Apple approves

----


## Android

### android status

```sh
[bundle exec] fastlane android status
```

Read-only check that the Google Play key works. Prints the version codes on each track

### android build

```sh
[bundle exec] fastlane android build
```

Build a signed release AAB. Uploads nothing. Pass archive:true when you will upload it by hand

### android internal

```sh
[bundle exec] fastlane android internal
```

Build and upload to Play internal testing. Listing text and images are left as they are

### android promote

```sh
[bundle exec] fastlane android promote
```

Move the latest release between Play tracks. Options: to:alpha|beta|production from:internal rollout:0.2

----

This README.md is auto-generated and will be re-generated every time [_fastlane_](https://fastlane.tools) is run.

More information about _fastlane_ can be found on [fastlane.tools](https://fastlane.tools).

The documentation of _fastlane_ can be found on [docs.fastlane.tools](https://docs.fastlane.tools).
