// The stylesheet's `@namespace` declarations (Selectors 4 §4, CSS Namespaces
// in CSS): a stylesheet may declare a namespace prefix (`@namespace a url(...)`)
// that its selectors use (`a|p`, `*[a|foo]`). The declarations are part of the
// stylesheet, not of any element, so a selector's namespace prefix resolves
// against them when the element's own namespace declarations do not bind it.
//
// The declarations are collected from a parsed rule tree (a top-level
// `@namespace` at-rule, or one inside an `@layer`/`@media` block) into a
// prefix-to-URI map. The element-level cascade merges a stylesheet's
// declarations with the element's own `xmlns` declarations (the element's win
// for the prefixes it declares) before matching a selector's namespace.

/// The namespace declarations of a stylesheet: each top-level `@namespace
/// <prefix> <uri>` at-rule maps its prefix to its URI. A declaration inside an
/// `@layer` or `@media` block counts too (the declarations are stylesheet-wide).
/// A later declaration of the same prefix wins (the cascade). The empty prefix
/// (the default namespace, `@namespace url(...)`) maps under the empty string.
public func stylesheetNamespaceDeclarations(_ rules: [Rule]) -> [String: String] {
    var declarations: [String: String] = [:]
    collectNamespaceDeclarations(rules, into: &declarations)
    return declarations
}

/// Walk a rule tree collecting its `@namespace` declarations.
func collectNamespaceDeclarations(_ rules: [Rule],
                                  into declarations: inout [String: String]) {
    for rule in rules {
        switch rule {
        case .qualified(let qualified):
            collectNamespaceDeclarations(qualified.childRules,
                                          into: &declarations)
        case .at(let atRule):
            switch atRule.name.lowercased() {
            case "namespace":
                if let (prefix, uri) = namespaceDeclaration(atRule.prelude) {
                    declarations[prefix] = uri
                }
            case "layer", "media", "supports", "container", "scope":
                // A block at-rule's contents can hold more rules (a nested
                // @namespace, or a qualified rule with child rules).
                if let block = atRule.block {
                    collectBlockNamespaceDeclarations(block,
                                                      into: &declarations)
                }
            default:
                break
            }
        }
    }
}

/// Walk a block's contents collecting its `@namespace` declarations.
func collectBlockNamespaceDeclarations(_ block: [BlockContent],
                                       into declarations: inout [String: String]) {
    for content in block {
        switch content {
        case .rule(let rule):
            collectNamespaceDeclarations([rule], into: &declarations)
        case .declarations:
            break
        }
    }
}

/// The (prefix, URI) pair an `@namespace` at-rule's prelude declares:
/// `@namespace <prefix> <uri>` or `@namespace <uri>` (the default namespace,
/// prefix ""). Returns nil when the prelude is not a valid declaration.
func namespaceDeclaration(_ prelude: [ComponentValue]) -> (String, String)? {
    // The prelude is a sequence of component values: an optional prefix ident,
    // then a <url> or <string> token (the URI). Walk the significant components.
    var prefix: String?
    var uri: String?
    for value in prelude {
        switch value {
        case .token(let token):
            switch token {
            case .whitespace, .semicolon:
                continue
            case .ident(let name):
                // The prefix (before the URI). The first ident is the prefix.
                if prefix == nil { prefix = name }
            case .url(let url):
                uri = url
            case .string(let string):
                uri = string
            default:
                return nil
            }
        case .function(let function):
            // A url() function token serializes as url(...); the tokenizer
            // produces .url for a bare url() but .function for some inputs.
            if function.name.lowercased() == "url",
               let uriComponent = function.value.first {
                if case .token(let token) = uriComponent,
                   case .string(let string) = token {
                    uri = string
                }
            }
        default:
            return nil
        }
    }
    guard let uri else { return nil }
    return (prefix ?? "", uri)
}