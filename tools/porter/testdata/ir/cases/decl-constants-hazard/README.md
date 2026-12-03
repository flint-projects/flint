# decl-constants-hazard

constants: a floating constant expression takes javac's folded value (IEEE, not D's compile-time arithmetic); a constant over another batch type's constant spells it through that type; a char constant outside java.* has no D type (R14).
