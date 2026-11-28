# Host Security Investigation workflow status

The frozen Defender investigation is preserved as historical evidence. Its source revision is `fb341a78eca1bb897e2ce09f1271dae39bbd7d11`, which is not an object in the relocated `abedkilany/Ventio` repository. The current repository intentionally starts with independent Git history.

The `Host Security Investigation` workflow remains present so its required check context is retained, but the suite is explicitly skipped by the CI selector, including manual full verification. The workflow must not import the old Git history or substitute a different revision: either action would change the frozen investigation. Existing evidence and the original investigation script remain in place. The script now exits with an explicit explanation if someone invokes it without the frozen commit available.

To run that investigation again, the exact frozen source must be provided as a separately reviewed source artifact with verifiable provenance. Until then, the check context reports that the historical-only suite was skipped, while the current product verification workflows continue to run.
