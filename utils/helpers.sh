#!/bin/bash

# ==========================================
#  HELPERS.SH - Validation & Backend Logic
# ==========================================

DB_ROOT="./databases"

# Ensure DB Root exists
mkdir -p "$DB_ROOT"

# --- VALIDATION FUNCTIONS ---

# Check if name contains only allowed characters
is_valid_name() {
    [[ -n "$1" && "$1" =~ ^[a-zA-Z][a-zA-Z0-9_]*$ ]]
}

# Check if a Database exists
table_exists() {
    local db_path="$1"
    local table_name="$2"
    [[ -f "$db_path/$table_name.meta" ]]
}

# Check if a Table exists inside the current DB
table_exists() {
    local db_path="$1"
    local table_name="$2"
    [[ -f "$db_path/$table_name.meta" ]]
}

# Check Data Type (int vs string)
validate_type() {
    local value="$1"
    local type="$2"
    
    if [[ "$type" == "int" ]]; then
        [[ "$value" =~ ^-?[0-9]+$ ]] && return 0
        return 1
    fi
    # Strings are always valid unless empty
    [[ -n "$value" ]] && return 0
    return 1
}

# Check Primary Key Uniqueness
# Usage: check_pk_unique "database_path" "table_name" "pk_value"
check_pk_unique() {
    local db_path="$1"
    local table="$2"
    local pk_val="$3"
    local data_file="$db_path/$table.data"

    # If data file doesn't exist, PK is unique by definition
    [[ ! -f "$data_file" ]] && return 0

    # Check first column (PK) for match
    if cut -d: -f1 "$data_file" | grep -qx "$pk_val"; then
        return 1 # Exists (Error)
    fi
    return 0 # Unique (OK)
}

# --- DATA RETRIEVAL ---

get_tables_list() {
    local db_path="$1"
    # Returns space-separated list of tables
    if [[ -d "$db_path" ]]; then
        ls "$db_path"/*.meta 2>/dev/null | xargs -n1 basename -s .meta
    fi
}
list_tables() {
    local tables=$(get_tables_list "$CURRENT_DB_PATH")
    if [[ -z "$tables" ]]; then
        zenity --info --text="No tables found."
    else
        zenity --list --title="Tables" --column="Table Name" $tables
    fi
}
get_db_list() {
    # Returns space-separated list of DBs
    ls -F "$DB_ROOT" | grep / | tr -d '/'
}

# --- SQL PARSER ENGINE ---
# Processes a raw SQL string and calls the appropriate Bash logic
process_sql_command() {
    local raw_input="$1"
    local input=$(echo "$raw_input" | sed 's/;$//' | xargs)
    local clean_input=$(echo "$input" | tr '[:upper:]' '[:lower:]')

    # --- DATABASE OPERATIONS ---
    if [[ "$clean_input" == "show databases" ]]; then
        echo "LIST_DBS"
    elif [[ "$clean_input" =~ ^create\ database\ ([a-z0-9_]+)$ ]]; then
        echo "CREATE_DB|${BASH_REMATCH[1]}"
    elif [[ "$clean_input" =~ ^drop\ database\ ([a-z0-9_]+)$ ]]; then
        echo "DROP_DB|${BASH_REMATCH[1]}"
    elif [[ "$clean_input" =~ ^use\ ([a-z0-9_]+)$ ]]; then
        echo "USE_DB|${BASH_REMATCH[1]}"

    # --- TABLE OPERATIONS ---
    elif [[ "$clean_input" == "show tables" ]]; then
        echo "LIST_TABLES"
    elif [[ "$clean_input" =~ ^select\ \*\ from\ ([a-z0-9_]+)$ ]]; then
        echo "SELECT_TABLE|${BASH_REMATCH[1]}"
    elif [[ "$clean_input" =~ ^create\ table\ ([a-z0-9_]+)\ \((.+)\)$ ]]; then
        echo "CREATE_TABLE|${BASH_REMATCH[1]}|${BASH_REMATCH[2]}"
    elif [[ "$clean_input" =~ ^insert\ into\ ([a-z0-9_]+)\ values\ \((.+)\)$ ]]; then
        # Capture from raw_input to keep casing for data
        local values=$(echo "$input" | sed -n 's/.*values\ *(.*)//p')
        echo "INSERT_TABLE|${BASH_REMATCH[1]}|${BASH_REMATCH[2]}"
    elif [[ "$clean_input" =~ ^update\ ([a-z0-9_]+)\ set\ ([0-9]+)=([^ ]+)\ where\ id=([a-z0-9_]+)$ ]]; then
        echo "UPDATE_RECORD|${BASH_REMATCH[1]}|${BASH_REMATCH[4]}|${BASH_REMATCH[2]}|${BASH_REMATCH[3]}"
    elif [[ "$clean_input" =~ ^delete\ from\ ([a-z0-9_]+)\ where\ id=([a-z0-9_]+)$ ]]; then
        echo "DELETE_RECORD|${BASH_REMATCH[1]}|${BASH_REMATCH[2]}"
    elif [[ "$clean_input" =~ ^drop\ table\ ([a-z0-9_]+)$ ]]; then
        echo "DROP_TABLE|${BASH_REMATCH[1]}"
    else
        echo "ERROR|Syntax Error"
    fi
}