<!-- Thanks for contributing to NoDoze! -->

## Summary

<!-- What does this PR change and why? Link the RFC/ADR/acceptance scenario it relates to. -->

## Related

- RFC / ADR:
- Acceptance scenario(s):

## Checklist

- [ ] `just check` passes locally (lint + format + tests + **100% coverage gate**)
- [ ] New behaviour has a Gherkin scenario in `docs/acceptance/` and a matching XCTest
- [ ] New files under `Sources/` are classified: added to `logic-manifest.txt`, **or** to `declaredExclusions` in `Tests/CoverageManifestTests.swift` with a reason (the suite fails until you do)
- [ ] New I/O shims are zero-branch (logic lifted into a tested pure function)
- [ ] Docs updated if behaviour or commands changed
