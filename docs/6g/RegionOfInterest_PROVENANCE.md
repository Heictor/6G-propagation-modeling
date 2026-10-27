# RegionOfInterest.m — source and local modifications

## Identified upstream example

- Publisher: MathWorks.
- Example: **Analyze SINR in 6G FR3 Network Using Digital Twin**.
- Documentation: https://www.mathworks.com/help/5g/ug/analyze-sinr-in-6g-fr3-network-using-digital-twin.html
- Example identifier: `pre6g/AnalyzeSINRIn6GFR3NetworkUsingDigitalTwinExample`.
- Supporting file: `RegionOfInterest.m`.
- Original notice: `Copyright 2025 The MathWorks, Inc.`
- Review baseline: user-supplied original helper and MATLAB file-comparison report.
  The report identifies MATLAB 25.2 (R2025b). The accompanying uploaded example
  live script records R2025b Update 4 in its release metadata. This is the reviewed
  baseline, not an assertion about every MathWorks release of the helper.

The standalone helper was compared with the previously reviewed repository
source. The supplied MATLAB report independently shows the original helper on
the left and the organized repository file on the right. This is static source
comparison, not execution or a remote inspection of the GitHub repository.

## SHA-256 evidence

| Reviewed file | SHA-256 |
| --- | --- |
| Uploaded upstream helper | `7e4bca91f467e05f94d378ef72ab9fc97b5856ed6b3410b9f066585bdcbc55e9` |
| Reviewed repository helper | `2556da18f650ff84b221e05ed35fee8376c6a314fcf80c3bcf42571c8b7f1cb2` |

Checksums describe the exact reviewed bytes, including line endings. If source
changes later, retain these as baseline evidence rather than claiming they match
an unreviewed revision.

## Confirmed local changes

1. **Property access:** `buildings` was moved from the protected-property block to
   the public-property block. This enables external geometry/material processing.
2. **Input layer:** the constructor reads the `multipolygons` layer instead of
   the upstream `buildingparts` layer. These layers are not asserted equivalent.
3. **Tag filter:** if the table has a `building` variable, rows with missing or
   empty values in that variable are removed before computing the AOI subset.

The filter is conditional: when the variable is absent, the block does nothing.
It tests presence/non-emptiness, not a complete semantic building classification;
for example, a nonempty `"no"` value is not excluded by that expression alone.
This observation is not a request to modify the frozen implementation.

Against this baseline, the source bodies of `GenerateRandomDrops`, `isIndoor`,
`plotMap` and the plotting helper are unchanged. Nevertheless, the layer/filter
changes alter the geometry passed to these methods and can affect accepted UE
locations, obstacles and downstream results. Do not describe the modification as
merely cosmetic, or infer numerical equivalence from unchanged method bodies.

These changes predate the directory migration; the migration retained the
reviewed `RegionOfInterest.m` bytes unchanged. No additional class modification
or scientific rerun was performed as part of this provenance review.

## Attribution and terms

This is an adaptation of a MathWorks example helper. The original notice is retained; the project's MIT license does not itself relicense the upstream portions. See [third-party notices](../../THIRD_PARTY_NOTICES.md) for the reviewed terms status.
