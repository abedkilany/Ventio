# S026 D-004 test attempt disposition

Only the named new test was run. An initial diagnostic attempt using byte-for-byte reads of the open SQLite/WAL files stalled before an assertion; the partial runner transcript is `aborted-diagnostic.log`, and no test result was counted. The test was changed to compare the disposable workspace's resource paths and complete live Note/Target record snapshots through the store API.

The first actual assertion attempt could not find the Preview application button because the new widget test had not set the tall viewport used by the existing S026 preview test. The new test now uses that same viewport. The final exact-selector run passed 1/0/0; its transcript is `test-final.log`. No successful test was repeated.
