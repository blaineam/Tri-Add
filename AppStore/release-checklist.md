# Tri-Add Release Checklist

## Pre-archive
- [ ] `swift test --package-path TriAddCore` green
- [ ] `xcodegen generate` clean
- [ ] Build TriAdd + TriAddWatch schemes (warnings-as-errors must pass)
- [ ] Bump `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in project.yml
- [ ] Smoke test on device: difficulty ramp, an inversion (anim + theme flip + indicator),
      earn a life, success/fail animations, music shift, walkthrough

## App Store Connect (one-time)
- [ ] App Group `group.com.cenode.Tri-Add` registered + assigned to all 3 app IDs
- [ ] Bundle IDs exist: `com.cenode.Tri-Add{,.messages,.watchkitapp}`
- [ ] New leaderboards created: `triadd.max.difficulty`, `triadd.coop.streak`, `triadd.global.wins`
      (legacy `grp.Rankings` already exists)
- [ ] New achievements created (`triadd.*`); legacy `grp.*` already exist
- [ ] Price set to Tier 5 ($4.99)
- [ ] Privacy = Data Not Collected
- [ ] Screenshots uploaded (iPhone 6.5", iPad 12.9", iMessage)

## Ship
- [ ] `../_shared/local-ci-archive.sh` (or Xcode Cloud) → upload build
- [ ] Build processed in TestFlight under app 860253889
- [ ] Internal test on iPhone 17 Pro Max
- [ ] Submit for review
- [ ] Update CHANGELOG, docs site, README
