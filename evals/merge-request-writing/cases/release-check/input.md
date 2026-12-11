Approved why:

The problem we're solving is that a release can reach production before its compatibility policy has been checked.

Source facts:

- The current release path has three steps: build the package, publish it, deploy it.
- The change inserts a compatibility check after the build and before publication.
- A failed compatibility check stops the path before publication.
- Build, publication, and deployment behaviour stay unchanged when the check passes.
- The compatibility check already exists as a command used manually by maintainers.
