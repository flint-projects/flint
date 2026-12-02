// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// The provider-equivalent baseline: the same Path and the same flint.os.path queries without Files, so the
// fixture's increment is the Files wrapper itself.
module app;

import flint.java.nio.file.path : Path;
import flint.os.path : FileAccess, PathFailure, PathKind, PathLinkMode, checkFileAccess, fileStatus;

@safe:

int main(string[] args)
{
    auto path = Path.of(args.length > 1 ? args[1] : args[0]).toString();
    PathFailure failure;
    auto status = fileStatus(path, PathLinkMode.follow, failure);
    auto access = checkFileAccess(path, FileAccess.read, failure);
    return (status.ok() ? 1 : 0) + (status.ok() && status.value.kind == PathKind.directory ? 2 : 0) + (
            access.ok() ? 4 : 0);
}
