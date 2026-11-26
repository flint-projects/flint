/// A library annotation (outside the project's src/), as Boot's and the framework's are.
module marker;

@safe:

/// The annotation whose declaration the test edits.
struct Marker
{
    /// Its default changes between the two generations.
    string level = "old";
}
