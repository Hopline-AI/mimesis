<!--
Copyright 2026 Hopline Private Limited
SPDX-License-Identifier: AGPL-3.0-or-later
-->

# Demo-day checklist

The launch steps from [spec 0014](../../specs/0014-showcase-launch.md#demo-day-checklist), in order. T is the day the thread goes up, and T−7 is seven days before it. The spec sets no launch date or posting time; the owner picks both ([Open questions](../../specs/0014-showcase-launch.md#open-questions)). Launch day ([#192](https://github.com/Hopline-AI/mimesis/issues/192)) is done when every box is ticked.

## T−7

- [ ] Freeze the release tag. Owner: @2002Bishwajeet
- [ ] Rerun the gate (`scripts/gate.sh`) on the tag. Owner: @2002Bishwajeet
- [ ] Rerun `mimesis bench --suite racer` on the tag. Owner: @2002Bishwajeet
- [ ] Rerun the agent eval on the tag. Owner: @2002Bishwajeet
- [ ] Regenerate the charts from the tag's runs only. Owner: @2002Bishwajeet

## T−5

- [ ] Finish the human name and trademark check for "Gilt Coast" ([#191](https://github.com/Hopline-AI/mimesis/issues/191)). Owner: @2002Bishwajeet
- [ ] Use the final name in the README and the game title. Owner: @2002Bishwajeet

## T−3

- [ ] Capture the final clip and stills from the tag ([#189](https://github.com/Hopline-AI/mimesis/issues/189)). Owner: @2002Bishwajeet
- [ ] Capture the timelapse from the tag ([#190](https://github.com/Hopline-AI/mimesis/issues/190)). Owner: @2002Bishwajeet
- [ ] Publish the release with `SHA256SUMS` and the hash of the toolchain that built it. Owner: @2002Bishwajeet

## T−2

- [ ] Deploy the browser build ([#177](https://github.com/Hopline-AI/mimesis/issues/177)). Owner: @2002Bishwajeet
- [ ] Test the browser build in Firefox and Chrome on Linux, macOS and Windows. Owner: @2002Bishwajeet
- [ ] Seed the leaderboard with three verified runs. Owner: @2002Bishwajeet

## T−1

- [ ] Dry-run the thread in drafts. Owner: @2002Bishwajeet
- [ ] Check every link, alt text and number in the thread against the bench JSON. Owner: @2002Bishwajeet
- [ ] Prepare answers for "is it really proved?" that link the verdict and the axiom list. Owner: @2002Bishwajeet

## T

- [ ] Post the thread. Owner: TBD (owner decision). The spec leaves the launch date and posting time to the owner.
- [ ] Pin the thread. Owner: @2002Bishwajeet
- [ ] Watch issues and the leaderboard workflow for abuse (rate limit, `rejected` label). Owner: @2002Bishwajeet

## T+1

- [ ] Post a follow-up with the eval details and how to reproduce the clip from the repo. Owner: @2002Bishwajeet
