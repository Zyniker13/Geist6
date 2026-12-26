// The inheritance walk (Cascade 5 §6.3): resolving an element's computed
// values by taking the cascade winner per property and, when a property has no
// declared value and the property is inherited, inheriting the parent's
// computed value.
//
// The walk is a pure function over a parent's computed-value map and the
// element's cascade input declarations, so every rule is testable in isolation.
// It does not read the DOM or match selectors; a caller resolves the cascade
// for an element (filtering the walker's output by selector matching and
// taking the cascadeWinner per property) and walks the tree, passing each
// element's parent computed values down.
//
// The inheritance rule (Cascade 5 §6.3): a property with no declared value on
// the element takes the parent's computed value when the property is inherited
// (`cssPropertyInherits[name] == true`), and is absent otherwise. A property
// with no entry in the table (a shorthand, an uncertain property, or an unknown
// property) is treated as not inherited — the safe default.

import Foundation

/// Resolve an element's computed values: the cascade winner per declared
/// property, plus the inherited value of each inherited property the element
/// does not declare.
///
/// - Parameters:
///   - parent: the parent element's computed values (property name to the
///     serialized computed value). An empty map for the root element (which
///     has no parent, so nothing is inherited).
///   - declarations: the element's cascade input declarations (the output of
///     `cascadeDeclarations` for the element, or a caller-built list). The
///     cascade winner per property is taken with `cascadeWinner`.
/// - Returns: a map of property name to its computed value (the serialized
///   declaration value). A declared property maps to its cascade winner's
///   value; an inherited property with no declared value maps to the parent's
///   value; anything else is absent.
public func inheritedValues(parent: [String: String],
                            declarations: [CascadeInputDeclaration])
    -> [String: String] {
    var result: [String: String] = [:]

    // Group the declarations by property name and take the cascade winner per
    // property. The cascade sort orders by origin/importance/layer/specificity/
    // order, so the last element of the sorted list is the winner.
    var byProperty: [String: [CascadeInputDeclaration]] = [:]
    for input in declarations {
        byProperty[input.declaration.name, default: []].append(input)
    }
    for (name, inputs) in byProperty {
        if let winner = cascadeWinner(inputs) {
            result[name] = computedValueString(winner.declaration)
        }
    }

    // Inherit each inherited property the element does not declare.
    for (name, parentValue) in parent {
        if result[name] == nil, cssPropertyInherits[name] == true {
            result[name] = parentValue
        }
    }

    return result
}

/// The computed-value string of a declaration: the serialized value without
/// the property name, the trailing `;`, or the `!important` flag (the
/// computed value is the value, not the declaration).
func computedValueString(_ declaration: Declaration) -> String {
    var value = serialize(componentValues: declaration.value)
        .trimmingCharacters(in: .whitespaces)
    // A declaration's value keeps its leading whitespace; trim it so the
    // computed value is the bare value.
    return value
}
