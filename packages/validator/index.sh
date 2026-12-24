#!/usr/bin/env bash

log::channel validator

cairn::assert_version 0.2.0 # @next-release

# Only mikefarah's yq v4 understands the expressions below; the Python yq and yq
# v3 share the binary name but not the syntax. v4.47.1 brought
# --yaml-fix-merge-anchor-to-spec: without it, a merged key wins over an
# explicit one that comes first.
__validator::check_yq() {
    local pattern='mikefarah/yq.* version v([^[:space:]]+)' version=""
    [[ "$(yq --version 2>&1)" =~ ${pattern} ]] && version="${BASH_REMATCH[1]}"

    if ! cairn::semver::is_valid "${version}"; then
        log::error "validator needs mikefarah's yq v4.47.1 or later (https://github.com/mikefarah/yq)"
        return 1
    fi
    if cairn::semver::is_older "${version}" 4.47.1; then
        log::error "validator needs mikefarah's yq v4.47.1 or later, not v${version}"
        return 1
    fi
}

cairn::assert_bin yq
__validator::check_yq || return 1

# Reserved: what goes through JSON, the data and the arguments of the built-ins,
# is encoded before and decoded after. JSON has no .inf or .nan: they cross it as
# strings with a `~` in front, and a string that starts with `~` gets a second
# one. They come back as Go writes them (`inf`, `-inf`, `nan`), the only text yq
# can compare with a number, and the same for every YAML spelling.
# __VALIDATOR_SPECIAL_FLOAT selects them, for the errors that show a constraint too.
declare -g __VALIDATOR_SPECIAL_FLOAT='tag == "!!float" and (tostring | test("^[-+]?\.(inf|Inf|INF|nan|NaN|NAN)$"))'
declare -g __VALIDATOR_ENCODE='with(.. | select(tag == "!!str" and test("^~")); . = "~" + .)
    | with(.. | select('"${__VALIDATOR_SPECIAL_FLOAT}"');
        . = "~" + (tostring | downcase | sub("^\+"; "") | sub("\."; "")))'
declare -g __VALIDATOR_DECODE='with(.. | select(tag == "!!str" and test("^~[^~]")); . = sub("^~"; "") | . tag = "!!float")
    | with(.. | select(tag == "!!str" and test("^~~")); . = sub("^~"; ""))'

# Reserved: how validator::validate_node reads the data into $data, and how each
# check parses its own copy of it. Through JSON, which leaves no alias, merge or
# custom tag: yq gives a wrong path to a key that comes from a merge.
declare -g __VALIDATOR_READ_DATA="(load_str(\"/dev/stdin\") | from_yaml | explode(.) | ${__VALIDATOR_ENCODE} | @json) as \$data"
declare -g __VALIDATOR_DATA="(\$data | from_yaml | ${__VALIDATOR_DECODE})"

# validator::eval_constraint <constraint> <data> [path]
#
# Prints an error {path, message} when the data breaks the constraint, nothing
# otherwise. A constraint is a built-in name or a {validate, message} map.
validator::eval_constraint() {
    local constraint="${1:?constraint}"
    local data="${2?data}"
    local path="${3:-.}"

    local schema errors
    schema="$(constraint="${constraint}" yq --null-input '{"constraints": [env(constraint)]}')" || return 1
    errors="$(validator::validate_node "${data}" "${schema}" "${path}")" || return 1

    validator::is_valid "${errors}" || yq '.[0]' <<< "${errors}"
}

# validator::validate_node <data> <schema> [path]
#
# Prints the errors as a YAML list, `[]` when the data is valid. A property
# missing from the data is not validated, unless the schema has it `required`.
validator::validate_node() {
    local data="${1?data}"
    local schema="${2:?schema}"
    local path="${3:-}"

    # An empty document has no node to run a constraint on.
    data="${data:-null}"

    local -a paths=() constraints=() checks=()
    __validator::build_checks paths constraints checks "${schema}" "${path}" || return 1

    # The data goes through stdin and the program through a pipe: Linux limits a
    # variable or an argument to 128 KB.
    local all
    printf -v all '%s, ' "${checks[@]}"
    __validator_prefix="${path}" yq --yaml-fix-merge-anchor-to-spec --null-input --from-file <(
        printf '%s' "${__VALIDATOR_READ_DATA} | [${all%, }] | flatten" '
            | with(.[]; .path = (([strenv(__validator_prefix) | select(. != "")] + (.path | map(tostring)) | join(".") | select(. != "")) // "."))
            | (.. style="")'
    ) <<< "${data}" && return 0

    # yq doesn't say which constraint failed: find it, now that speed doesn't matter.
    if ! yq '.' <<< "${data}" &>/dev/null; then
        log::error "Invalid YAML data provided"

        return 1
    fi
    local i
    for i in "${!checks[@]}"; do
        yq --yaml-fix-merge-anchor-to-spec --null-input --from-file <(
            printf '%s' "${__VALIDATOR_READ_DATA} | ${checks[i]}"
        ) <<< "${data}" &>/dev/null && continue
        log::error "Failed to evaluate constraint '${constraints[i]}' at '${paths[i]}'."
        break
    done

    return 1
}

# Turns the schema into yq expressions, one per check, in the order they run.
# Each one gives the list of its errors, from the data in $data (JSON). The path
# of an error is the list of its keys and indexes, which yq knows. The one in
# <paths> is the schema's, with `*` for the elements of a list. Fails on the first
# mistake in the schema.
__validator::build_checks() {
    local -n _paths="${1}" _constraints="${2}" _checks="${3}"

    local rows
    rows="$(__validator::flatten_schema "${4}")" || return 1

    # The built-ins, by name. Names are JSON strings here, quotes included.
    # `needs` says what the argument must be, and is empty for a built-in that
    # takes none.
    local -A needs=() expressions=() messages=()

    local steps name args validate message given type
    while IFS= read -r steps && IFS= read -r name && IFS= read -r args \
        && IFS= read -r validate && IFS= read -r message && IFS= read -r given \
        && IFS= read -r type; do
        # From the schema's path to the node (`properties` and a key, or `items`,
        # at each level) to yq's path to the data, and to its parent.
        local -a step=()
        [[ -z "${steps}" ]] || IFS=$'\t' read -ra step <<< "${steps}"
        local at="${5}" parent="" node="" key="" i
        for (( i = 0; i < ${#step[@]}; i++ )); do
            parent="${node}"
            if [[ "${step[i]}" == '"items"' ]]; then
                key=""
                node+=" | select(kind == \"seq\") | .[]"
                at+="${at:+.}*"
            else
                key="${step[++i]}"
                node+=" | select(kind == \"map\" and has(${key})) | .[${key}]"
                at+="${at:+.}${key:1:-1}"
            fi
        done
        at="${at:-.}"

        case "${type}" in
            built-in)
                needs["${name}"]="${given}"
                expressions["${name}"]="${validate}"
                messages["${name}"]="${message}"
                continue
                ;;
            keys)
                message='"Unknown key"'
                [[ "${given}" == "[]" ]] || message='"Unknown key, should be one of: {args}"'

                _paths+=("${at}")
                _constraints+=("${given}")
                _checks+=("(
                    [${__VALIDATOR_DATA} ${node} | select(kind == \"map\") | {\"path\": path, \"extra\": (keys | map(tostring) | . - ${given})}]
                    | map(select(.extra | length > 0))
                    | map(.path as \$path | .extra[] | {\"path\": \$path + [.], \"message\": $(__validator::message "${message}" "${given}")})
                )")
                continue
                ;;
            exists)
                if [[ -z "${key}" ]]; then
                    if [[ "${at}" == "." ]]; then
                        log::error "The root can't be 'required': it has no parent."
                    else
                        log::error "'${at}' can't be 'required': only a property can."
                    fi

                    return 1
                fi
                _paths+=("${at}")
                _constraints+=("required")
                _checks+=("(
                    [${__VALIDATOR_DATA} ${parent} | select(kind == \"map\") | select(has(${key}) | not) | {\"path\": path}]
                    | map({\"path\": .path + [${key}], \"message\": \"Key is required\"})
                )")
                continue
                ;;
            map | list)
                local kind=map
                [[ "${type}" == map ]] || kind=seq
                _paths+=("${at}")
                _constraints+=("${type}")
                _checks+=("(
                    [${__VALIDATOR_DATA} ${node} | select(. != null and kind != \"${kind}\") | {\"path\": path}]
                    | map({\"path\": .path, \"message\": \"Should be a ${type}\"})
                )")
                continue
                ;;
            schema) log::error "The schema of '${at}' must be a map, not '${given}'."; return 1 ;;
            properties) log::error "'properties' must be a map, not '${given}'."; return 1 ;;
            constraints) log::error "'constraints' must be a list, not '${given}'."; return 1 ;;
            required | allow_extra_keys) log::error "'${type}' must be true or false, not '${given}'."; return 1 ;;
            several) log::error "Several constraints in one item of the list: '${given}'."; return 1 ;;
            "wrong arguments") log::error "Constraint '${name:1:-1}' needs ${needs["${name}"]}."; return 1 ;;
            both) log::error "The schema of '${at}' has both 'items' and 'properties'."; return 1 ;;
            "unknown key") log::error "The schema of '${at}' has an unknown key: '${given:1:-1}'."; return 1 ;;
        esac

        local variables=""
        if [[ -n "${name}" ]]; then
            local label="${name:1:-1}"
            if [[ -z "${expressions["${name}"]:-}" ]]; then
                log::error "unknown constraint '${label}'"

                return 1
            fi
            validate="${expressions["${name}"]}"
            [[ -n "${message}" ]] || message="${messages["${name}"]}"

            # flatten_schema has checked the arguments of a built-in that takes some.
            if [[ -n "${needs["${name}"]}" ]]; then
                args="(${args} | ${__VALIDATOR_DECODE})"
                variables="${args} as \$args | "
                message="$(__validator::message "${message}" "${args}")"
            elif [[ -n "${args}" && "${args}" != null ]]; then
                log::error "Constraint '${label}' takes no arguments."

                return 1
            fi
        elif [[ "${type}" != "!!map" ]]; then
            log::error "Constraint type '${type}' not handled."

            return 1
        elif [[ -z "${validate}" || -z "${message}" ]]; then
            log::error "Invalid constraint provided: '${given}'. 'validate' and 'message' are required."

            return 1
        fi

        _paths+=("${at}")
        _constraints+=("${given}")
        # Two yq traps. Reading a missing key creates it, so each check parses
        # its own copy of the data. A constant after an empty select() is still
        # printed, so the error is built in a second map().
        _checks+=("(
            [${__VALIDATOR_DATA} ${node} | {\"path\": path, \"result\": [${variables}eval(${validate})]}]
            | map(select((.result | length == 1) and (.result[0] == false)))
            | map({\"path\": .path, \"message\": ${message}})
        )")
    done <<< "${rows}"
}

# Prints the yq expression of a message, with the arguments in place of {args}:
# one value, or the items of a list, separated by `, `. Only strings are quoted,
# so that `1` and `'1'` differ.
__validator::message() {
    printf '%s' "(${1} | split(\"{args}\") | join(${2} | [.] | flatten
        | ((.[] | select(tag == \"!!str\")) |= (\"'\" + . + \"'\")) | map(tostring) | join(\", \")))"
}

# Prints the built-ins, then the constraints of each schema node, as rows of 7
# lines: the path of the node in the schema (its keys, separated by tabs), the
# name and the arguments of a built-in, `validate`, `message`, the constraint as
# given and its yq tag. A line that doesn't apply is empty. The strings are JSON:
# one line each, and valid literals in a yq expression. The tag is last because
# $(…) drops trailing empty lines.
#
# Other rows have their own word in place of the tag: `built-in` (what is given
# is what its argument must be, as text, or empty), `exists` (the node is
# required), `map` (it has properties), `list` (it has items), `both`, `keys`
# (the only keys it may have), `unknown key`, `several` (constraints in one
# item), `wrong arguments` (to a built-in), and for a value of the wrong kind,
# `schema` or the key of the schema that holds it.
__validator::flatten_schema() {
    local schema="${1}"

    # BASH_SOURCE[0] is the file that defined this function, at the package root.
    local builtins
    builtins="$(< "${BASH_SOURCE[0]%/*}/resources/constraints.yaml")" || return 1

    # The schema nodes are the root and every properties.<key> and items, at any
    # depth.
    #
    # yq runs an expression on all the nodes at once. So inside [ .. ], the object
    # holds a value from `.` (with constants only, yq would print one for the
    # nodes that select() dropped), and with() is what handles them one by one.
    # shellcheck disable=SC2016 # yq's variables
    builtins="${builtins}" yq --yaml-fix-merge-anchor-to-spec '
        env(builtins) as $builtins
        | explode(.)
        | [
            ..
            | (path | map(tostring | @json) | join("\t")) as $steps
            | select($steps | test("^((\"properties\"\t[^\t]+|\"items\")(\t|$))*$"))
            | select(. != null)
            | {"steps": $steps, "node": .}
        ]
        | with(.[]; .rows = [])
        | with(.[] | select(.node | kind != "map");
            .rows += [{"type": "schema", "given": .node}] | .node = {})
        | with(.[] | select(.node.properties != null and (.node.properties | kind != "map"));
            .rows += [{"type": "properties", "given": .node.properties}] | .node.properties = null)
        | with(.[] | select(.node.constraints != null and (.node.constraints | kind != "seq"));
            .rows += [{"type": "constraints", "given": .node.constraints}] | .node.constraints = null)
        | with(.[] | select(.node.allow_extra_keys != null and (.node.allow_extra_keys | tag != "!!bool"));
            .rows += [{"type": "allow_extra_keys", "given": .node.allow_extra_keys}] | .node.allow_extra_keys = true)
        | with(.[] | select(.node.required != null and (.node.required | tag != "!!bool"));
            .rows += [{"type": "required", "given": .node.required}] | .node.required = null)
        | with(.[]; .unknown = (.node | keys | map(tostring) | map(select(test("^x-") | not))
            | . - ["constraints", "properties", "items", "required", "allow_extra_keys"]))
        | with(.[] | select(.unknown | length > 0);
            .rows += (.unknown | map({"type": "unknown key", "given": .})))
        | with(.[] | select(.node.required == true);
            .rows += [{"type": "exists", "given": true}])
        | with(.[] | select(.node.properties != null);
            .rows += [{"type": "map", "given": true}])
        | with(.[] | select(.node | has("items"));
            .rows += [{"type": "list", "given": true}])
        | with(.[] | select(.node.properties != null) | select(.node | has("items"));
            .rows += [{"type": "both", "given": true}])
        | with(.[] | select(.node.constraints != null);
            .rows += (.node.constraints | map({"type": tag, "given": .})))
        | with(.[] | select((.node.properties != null and .node.allow_extra_keys != true) or .node.allow_extra_keys == false);
            .rows += [{"type": "keys", "given": (.node.properties // {} | keys | map(tostring))}])
        | map(select(.rows | length > 0))
        | map(.steps as $steps | .rows[] | {"steps": $steps, "type": .type, "given": .given})

        | with(.[]; .name = "" | .args = "" | .validate = "" | .message = "")
        | with(.[] | select(.type == "!!str"); .name = (.given | @json))
        | with(.[] | select(.type | test("^!")) | select(.given | kind == "map") | select(.given | has("validate"));
            .validate = (.given.validate | tostring | @json))
        | with(.[] | select(.type | test("^!")) | select(.given | kind == "map") | select(.given.message != null);
            .message = (.given.message | tostring | sub("\n+$", "") | @json))
        | with(.[] | select(.type | test("^!")) | select(.given | kind == "map");
            .parts = (.given | to_entries | map(select(.key != "message"))))
        | with(.[] | select(.parts | length > 1); .type = "several")
        | with(.[] | select(.type == "!!map") | select(.parts | length == 1) | select(.parts[0].key != "validate");
            .name = (.parts[0].key | tostring | @json) | .args = (.parts[0].value | '"${__VALIDATOR_ENCODE}"' | @json)
            | .builtin = (.parts[0].key | tostring) | .arguments = (.args | from_yaml | '"${__VALIDATOR_DECODE}"'))
        | with(.[] | select(.type == "!!str"); .builtin = .given)

        # The arguments of a built-in that takes some, run through its
        # check_args, as `validate` sees them: decoded from their JSON, as the
        # encoding changed the node itself. Not in build_checks: it would take
        # a yq process each.
        # has() first: .[$name] would read `enu*` as a pattern.
        | with(.[] | select(.builtin != null) | select(.builtin as $name | $builtins | has($name));
            .builtin as $name | .needs = ($builtins | .[$name] | .args))
        | with(.[] | select(.needs != null) | select(.arguments == null);
            .type = "wrong arguments")
        | with(.[] | select(.needs != null) | select(.arguments != null);
            .builtin as $name | .arguments as $args
            | .valid = ([eval($builtins | .[$name] | .check_args)] | (length == 1 and .[0] == true)))
        | with(.[] | select(.valid == false); .type = "wrong arguments")
        # Shown as written: a special float as a string, which JSON has.
        | with(.[]; .given |= (with(.. | select('"${__VALIDATOR_SPECIAL_FLOAT}"'); . tag = "!!str") | @json))

        | ($builtins | to_entries | map({
            "steps": "", "name": (.key | @json), "args": "",
            "validate": (.value.validate | @json), "message": (.value.message | @json),
            "given": (.value.args // ""), "type": "built-in"
        })) + .
        | .[]
        | [.steps, .name, .args, .validate, .message, .given, .type]
        | .[]
    ' <<< "${schema}" || {
        log::error "Invalid YAML schema provided"

        return 1
    }
}

# validator::is_valid <errors>
#
# Returns 0 when the errors that validator::validate_node printed are `[]`, 1
# otherwise.
validator::is_valid() {
    local errors="${1?errors}"

    [[ "[]" == "${errors}" ]] && return 0
    return 1
}
