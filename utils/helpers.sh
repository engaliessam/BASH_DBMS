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
    # Normalize input: lowercase, remove semicolon, trim spaces
    local input=$(echo "$1" | tr '[:upper:]' '[:lower:]' | sed 's/;$//' | xargs)
    local current_db_path="$2"

    # --- 1. SELECT ---
    if [[ "$input" =~ ^select\ \*\ from\ ([a-z0-9_]+)$ ]]; then
        echo "SELECT_TABLE|${BASH_REMATCH[1]}"

    # --- 2. CREATE TABLE ---
    # Syntax: create table name (col1:type,col2:type)
    elif [[ "$input" =~ ^create\ table\ ([a-z0-9_]+)\ \((.+)\)$ ]]; then
        echo "CREATE_TABLE|${BASH_REMATCH[1]}|${BASH_REMATCH[2]}"

    # --- 3. INSERT ---
    # Syntax: insert into name values (val1,val2,val3)
    elif [[ "$input" =~ ^insert\ into\ ([a-z0-9_]+)\ values\ \((.+)\)$ ]]; then
        echo "INSERT_TABLE|${BASH_REMATCH[1]}|${BASH_REMATCH[2]}"

    # --- 4. DELETE ---
    # Syntax: delete from name where id=5
    elif [[ "$input" =~ ^delete\ from\ ([a-z0-9_]+)\ where\ id=([a-z0-9_]+)$ ]]; then
        echo "DELETE_RECORD|${BASH_REMATCH[1]}|${BASH_REMATCH[2]}"

    # --- 5. UPDATE ---
    # Syntax: update name set col_index=value where id=5
    elif [[ "$input" =~ ^update\ ([a-z0-9_]+)\ set\ ([0-9]+)=([^ ]+)\ where\ id=([a-z0-9_]+)$ ]]; then
        echo "UPDATE_RECORD|${BASH_REMATCH[1]}|${BASH_REMATCH[4]}|${BASH_REMATCH[2]}|${BASH_REMATCH[3]}"

    # --- 6. DROP ---
    elif [[ "$input" =~ ^drop\ table\ ([a-z0-9_]+)$ ]]; then
        echo "DROP_TABLE|${BASH_REMATCH[1]}"
    # Inside process_sql_command...
    elif [[ "$input" == "show tables" ]]; then
        echo "LIST_TABLES"

    else
        echo "ERROR|Unsupported SQL syntax or missing parameters."
        return 1
    fi
}
