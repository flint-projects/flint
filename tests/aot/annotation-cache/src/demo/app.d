/// The application: one component carrying the library annotation.
module demo.app;

import flint.boot.autoconfigure : FlintBootApplication;
import flint.stereotype : Component;
import marker : Marker;

@safe:

/// The scanned package's application class.
@FlintBootApplication
final class DemoApplication
{
}

/// A component annotated with the library's Marker, its default level.
@Component
@Marker
class Marked
{
}
