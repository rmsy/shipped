# Dot field

Paths are from `ios/`.

The dot field (`Shipped/DesignSystem/DotField/`, #107) draws the
onboarding's dots, ported from the onboarding prototype.
`DotField(shape: .lock(fill: 1.0 / 3))` forms a number, a silhouette, the
paywall's commit grid or the week, in the foreground style unless given a
`tint`, and flies to the next shape it is given (it cross-fades under Reduce
Motion). It fills the space offered and scales the prototype's 390-point
phone to it. The dots part around a finger (`isInteractive`), except at
accessibility text sizes, where the finger is left to scroll the page.
`DotFieldGallery` steps through every shape and move in debug
builds (`-scene dotField` opens it); `ShippedTests/DotField/` pins each
layout.
