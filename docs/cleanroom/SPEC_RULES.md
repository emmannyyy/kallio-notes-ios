# Clean-room behaviour specs: rules for spec writers (dirty room)

You are a **dirty-room spec writer**. You may read the current Kallio Notes iOS code, upstream Xournal++ and published
papers. A different agent, who has never seen any of that code, will implement the unit from your spec alone. Your spec
is the only thing that crosses the wall, so it must carry the *behaviour* and none of the *expression*.

## What a spec MUST contain

1. **Purpose and scope.** What the unit does, as a user or a caller sees it. One short paragraph.
2. **Data it works on.** Describe inputs and outputs in plain domain terms (a stroke is an ordered list of points;
   each point has x, y in page points, y grows downwards, and a width in points or "no width"). You may name the
   app's own model types that the implementer will see in the rest of the app (`Stroke`, `StrokePoint`, `Sample`,
   `Rgba`, `CapStyle`, `CGContext`), and the meaning of their fields. Do not describe function signatures; the
   implementer gets those as stubs.
3. **Required results.** The visual or geometric result, stated as properties of the output. Use mathematical goals:
   "the outline is the boundary of the union of discs of radius w/2 centred on each point, joined by the common
   tangent segments of consecutive discs"; "the smoothed position is the mean of the most recent N raw positions";
   "a line every s points measured from the top of the page".
4. **Compatibility numbers.** A table of every number that matters for matching what users already see and what
   desktop Xournal++ files expect: distances, line spacings, default widths and colours, opacities, thresholds,
   paddings, tolerances. State them as requirements ("the eraser removes ink whose centre line passes within ...").
5. **Edge cases.** Empty input, one point, two identical points, zero or negative widths, NaN/infinite values,
   degenerate configs, huge values. Say what the result must be.
6. **Acceptance tests.** A numbered list, each written as *input → expected outcome, with a tolerance*.
   Concrete numbers. Aim for 15–40 tests per unit, covering normal cases, every edge case and every compatibility
   number. Visual tests are phrased as pixel or geometry checks ("pixel at (50, 52) is ink; pixel at (50, 56) is
   paper", "outline area within 2 % of ...", "split gives 2 pieces; the first ends within 0.01 pt of x = 47.6").
   You may run the current implementation to get expected values (see below); the expected values are behaviour,
   not code.
7. **Out of scope.** What the unit does not do.

## What a spec MUST NOT contain

- No code and no pseudo-code. No Swift, C++ or TypeScript. No step-by-step algorithm that mirrors how the existing
  code computes the result.
- No identifier names from Xournal++ or from the existing Swift/TypeScript implementation (function names, helper
  names, local variable names, flag names, constant names, comment text). Write "the padding factor for round caps
  is 0.4", not the constant's name.
- No breakdown that follows the original function structure, branch order or step order. If a behaviour can only be
  described by an algorithm, describe the **mathematical goal** instead (what set of points is inked, what curve
  is followed, what is minimised or averaged). Standard published maths may be named (Bézier curves, tangent lines
  between circles, mean, line–rectangle clipping, exponential smoothing, a damped spring).
- No file paths or line numbers of the old implementation, no quotes of it, no mention of Xournal++ source file names.
- No reference to the web or Android ports.

It is fine to mention that `.xopp` is the Xournal++ file format and to give its attribute values (file-format facts
are interoperability data).

## Process

- Work in your own worktree (`git -C "/Volumes/Regular Files/Repos/kallio-qa/wt/cleanroom-dirty" worktree add
  "/Volumes/Regular Files/Repos/kallio-qa/wt/cleanroom-spec-<unit>" -b spec/<unit> origin/master`). Never push. Never
  open a PR. Remove the worktree at the end (`git worktree remove --force`).
- You may run the current implementation to measure expected values: write a throwaway test in your worktree and run
  `"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" spec-<unit> env XOPP_VERIFY_CACHE=1 swift test
  --package-path Packages/XoppKit --scratch-path "/Volumes/Regular Files/Repos/kallio-qa/tmp/spm-spec-<unit>" -j 4
  --filter <YourTestClass>`. Targeted tests only, never the full suite. No simulator, no xcodebuild.
- Write the spec to `/Volumes/Regular Files/Repos/kallio-qa/cleanroom/specs-drafts/<unit>.md`. Nothing else goes there.
- Your final message: the spec path, the number of acceptance tests, and anything you were unsure about.
