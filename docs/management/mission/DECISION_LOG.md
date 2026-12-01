# R006 — Decision log

| ID | Decision | Status |
| --- | --- | --- |
| R006-L01 | Owner authorizes B1–B4 as prepared; no further routine approval required for focused repair/retest and necessary final batch. | AUTHORIZED |
| R006-L02 | Freeze initial candidate 82980c3ad62757fd4a16adc04d9993970c5a3d5b; all repairs on lead/refactoring-r006-repairs, source-specific evidence retained. | Binding |
| R006-L03 | No Release, main merge, new features or weakened assertions. B4 Windows executable/lock evidence required for S020; no substitute. | Binding |
| R006-L04 | Lead GitHub connector lacks fresh workflow dispatch; worker may dispatch through its own authorized GitHub CLI/API. No execution claimed yet. | Pending execution |
| R006-L05 | Owner approves permanent Linux-first execution routing; main policy/AGENTS revision 1d20751d79e38c41b00ba6a0ee75d210efbaeb23. D-002 applies to the existing authorized repair/retest cycle only. Portable focused checks locally first, Windows-specific and comprehensive acceptance on GitHub Actions, documented fallback only if local blocked; actual B4 Windows evidence still mandatory. No redundant execution, no change to gate scope or frozen candidate. | Binding |
| R006-L06 | 2026-12-01T13:40:47+02:00: Owner approves D-003. Worker remains active for bounded infrastructure diagnosis and outstanding B2/B3 evidence; new B1 full-regression dispatches held pending Lead RESUME. Preserve exact-revision successful evidence; no checksum bypass, dependency/workflow changes without Lead approval, or speculative product edits. Narrow assertion corrections in 299d92a accepted by source review only. | Binding |
| R006-L07 | Lead retrieved existing B3 artifact 15484381922. Root cause is missing V: drive before test behavior; additionally runner clears support-directory environment variable required by the test. D-004 authorizes narrow isolated fixture/runner setup correction and one focused B3 retest only; B1 HOLD remains. | Binding |
| R006-L08 | Owner/Lead local Windows handoff; source-reviewed B3 scroll-only commit 7efa5af pushed. Owner reports 1 pass/0 fail/0 skip, exit 0, at 14:21–14:23 local; raw evidence and generated-plugin differences to be reviewed. D-005 holds cloud execution and B1; B4 remains pending. | Binding |
