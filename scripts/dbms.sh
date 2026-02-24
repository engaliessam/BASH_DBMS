#!/bin/bash

# ==========================================
#  MAIN.SH - GUI & Flow Control
# ==========================================

# 1. Source the backend logic
if [ -f "../utils/helpers.sh" ]; then
    source "../utils/helpers.sh"
else
    zenity --error --text="Critical Error: helpers.sh not found!"
    exit 1
fi

CURRENT_DB_PATH=""
CURRENT_DB_NAME=""

# --- GUI FUNCTIONS ---

gui_create_database() {
    local name=$(zenity --entry --title="Create DB" --text="Enter Database Name:")
    [[ -z "$name" ]] && return

    if ! is_valid_name "$name"; then
        zenity --error --text="Invalid Name! Alphanumeric only."
        return
    fi

    if db_exists "$name"; then
        zenity --error --text="Database already exists!"
        return
    fi

    mkdir -p "$DB_ROOT/$name"
    zenity --info --text="Database '$name' Created."
}

gui_connect_database() {
    local dbs=$(get_db_list)
    [[ -z "$dbs" ]] && zenity --error --text="No databases found." && return

    local selected=$(zenity --list --title="Connect" --column="Databases" $dbs --height=400)
    
    if [[ -n "$selected" ]]; then
        CURRENT_DB_NAME="$selected"
        CURRENT_DB_PATH="$DB_ROOT/$selected"
        table_menu
    fi
}
gui_drop_database() {
    # Get the list of existing databases using your helper
    local dbs=$(get_db_list)
    
    if [[ -z "$dbs" ]]; then
        zenity --error --text="No databases available to drop."
        return
    fi

    # Let the user select which one to delete
    local selected=$(zenity --list --title="Drop Database" \
        --text="Select a database to PERMANENTLY delete:" \
        --column="Database Name" $dbs --width=300 --height=400)

    if [[ -n "$selected" ]]; then
        # Safety confirmation
        zenity --question --text="Are you sure you want to delete '$selected'?\nThis will erase all tables and data!"
        
        if [[ $? -eq 0 ]]; then
            rm -r "$DB_ROOT/$selected"
            zenity --info --text="Database '$selected' has been deleted."
            
            # If the deleted DB was the one we were connected to, clear the connection
            if [[ "$CURRENT_DB_NAME" == "$selected" ]]; then
                CURRENT_DB_NAME=""
                CURRENT_DB_PATH=""
            fi
        fi
    fi
}
gui_create_table() {
    local t_name=$(zenity --entry --title="New Table" --text="Table Name:")
    [[ -z "$t_name" ]] && return

    if ! is_valid_name "$t_name"; then zenity --error --text="Invalid Name"; return; fi
    if table_exists "$CURRENT_DB_PATH" "$t_name"; then
        zenity --error --text="Error: Table '$t_name' already exists in this database!"
        return
    fi

    # Define PK
    local pk=$(zenity --entry --title="Primary Key" --text="Name of PK Column (Int):")
    [[ -z "$pk" ]] && return
    
    echo "$pk:int:pk" > "$CURRENT_DB_PATH/$t_name.meta"

    # Add Columns Loop
    while zenity --question --text="Add another column?"; do
        local form=$(zenity --forms --title="Add Column" --add-entry="Name" --add-combo="Type" --combo-values="int|string")
        [[ -z "$form" ]] && break
        
        local c_name=$(echo "$form" | cut -d'|' -f1)
        local c_type=$(echo "$form" | cut -d'|' -f2)
        
        echo "$c_name:$c_type" >> "$CURRENT_DB_PATH/$t_name.meta"
    done
    
    touch "$CURRENT_DB_PATH/$t_name.data"
    zenity --info --text="Table Created."
}
gui_insert() {
    local t_list=$(get_tables_list "$CURRENT_DB_PATH")
    [[ -z "$t_list" ]] && zenity --error --text="No tables found." && return
    
    local t_name=$(zenity --list --title="Insert Into" --column="Tables" $t_list)
    [[ -z "$t_name" ]] && return

    local meta="$CURRENT_DB_PATH/$t_name.meta"
    local cmd=(zenity --forms --title="Insert: $t_name" --text="Enter Data")

    # Arrays to hold metadata for validation
    local col_types=()
    local col_names=()

    # Read meta file to build the Zenity form
    while IFS=: read -r col dtype extra; do
        cmd+=(--add-entry="$col ($dtype)")
        col_names+=("$col")
        col_types+=("$dtype")
    done < "$meta"

    local result=$("${cmd[@]}")
    [[ -z "$result" ]] && return

    # FIX 1: Convert Zenity's "|" output to our ":" format
    local row_data=$(echo "$result" | tr '|' ':')

    # FIX 2: Separate local declaration from the read command to avoid "invalid identifier"
    local values
    IFS=':' read -r -a values <<< "$row_data"

    # --- VALIDATION ---

    # 1. Check Primary Key Uniqueness (assuming 1st column is PK)
    if ! check_pk_unique "$CURRENT_DB_PATH" "$t_name" "${values[0]}"; then
        zenity --error --text="Primary Key '${values[0]}' already exists!"
        return
    fi

    # 2. Check Data Types for every column
    for ((i=0; i<${#values[@]}; i++)); do
        # validate_type must be defined in helpers.sh
        if ! validate_type "${values[i]}" "${col_types[i]}"; then
            zenity --error --text="Invalid data for column '${col_names[i]}'. Expected ${col_types[i]}."
            return
        fi
    done

    # 3. Final Append
    echo "$row_data" >> "$CURRENT_DB_PATH/$t_name.data"
    zenity --info --text="Row Inserted successfully into $t_name."
}
gui_select() {
    local t_list=$(get_tables_list "$CURRENT_DB_PATH")
    local t_name=$(zenity --list --title="View Table" --column="Tables" $t_list)
    [[ -z "$t_name" ]] && return

    # Build Zenity Columns
    local zen_cols=()
    while IFS=: read -r col dtype extra; do
        zen_cols+=(--column="$col")
    done < "$CURRENT_DB_PATH/$t_name.meta"

    local data=$(tr ':' '\n' < "$CURRENT_DB_PATH/$t_name.data")
    zenity --list --title="Data: $t_name" "${zen_cols[@]}" $data --width=600 --height=400
}

gui_update_record() {
    local tables=$(get_tables_list "$CURRENT_DB_PATH")
    [[ -z "$tables" ]] && zenity --error --text="No tables found." && return

    # 1. Select Table
    local t_name=$(zenity --list --title="Update Record" --column="Table Name" $tables)
    [[ -z "$t_name" ]] && return

    # 2. Identify Record via PK
    local pk=$(zenity --entry --title="Search" --text="Enter Primary Key (ID) of the record to update:")
    [[ -z "$pk" ]] && return

    if ! grep -q "^$pk:" "$CURRENT_DB_PATH/$t_name.data"; then
        zenity --error --text="Record with PK '$pk' not found."
        return
    fi

    # 3. Choose Column to modify
    local cols=""
    local i=1
    while IFS=: read -r col type extra; do
        cols="$cols $i $col"
        ((i++))
    done < "$CURRENT_DB_PATH/$t_name.meta"

    local col_idx=$(zenity --list --title="Select Column" --column="ID" --column="Column Name" $cols)
    [[ -z "$col_idx" ]] && return

    # 4. Get New Value
    local new_val=$(zenity --entry --title="Update" --text="Enter new value for selected column:")
    [[ -z "$new_val" ]] && return

    # 5. Execute Update (using awk to swap the specific field)
    awk -v pk="$pk" -v col="$col_idx" -v val="$new_val" -F: 'BEGIN {OFS=":"} {if ($1 == pk) $col = val; print $0}' "$CURRENT_DB_PATH/$t_name.data" > temp.data && mv temp.data "$CURRENT_DB_PATH/$t_name.data"

    zenity --info --text="Record updated successfully."
}
gui_delete_record() {
    local tables=$(get_tables_list "$CURRENT_DB_PATH")
    [[ -z "$tables" ]] && zenity --error --text="No tables found." && return

    local t_name=$(zenity --list --title="Delete Record" --column="Table Name" $tables)
    [[ -z "$t_name" ]] && return

    local pk=$(zenity --entry --title="Delete" --text="Enter Primary Key (ID) to delete:")
    [[ -z "$pk" ]] && return

    if grep -q "^$pk:" "$CURRENT_DB_PATH/$t_name.data"; then
        zenity --question --text="Are you sure you want to delete record '$pk'?"
        if [[ $? -eq 0 ]]; then
            sed -i "/^$pk:/d" "$CURRENT_DB_PATH/$t_name.data"
            zenity --info --text="Record deleted."
        fi
    else
        zenity --error --text="Record not found."
    fi
}
gui_drop_table() {
    local tables=$(get_tables_list "$CURRENT_DB_PATH")
    [[ -z "$tables" ]] && zenity --error --text="No tables found." && return

    local selected=$(zenity --list --title="Drop Table" --column="Table Name" $tables)
    [[ -z "$selected" ]] && return

    zenity --question --text="Are you sure you want to DELETE table '$selected' and all its data?"
    if [[ $? -eq 0 ]]; then
        rm "$CURRENT_DB_PATH/$selected.meta" "$CURRENT_DB_PATH/$selected.data"
        zenity --info --text="Table '$selected' has been dropped."
    fi
}
# --- SQL TERMINAL LOGIC ---
gui_sql_console() {
    # Simple SQL Wrapper
    while true; do
        local query=$(zenity --entry --title="SQL Console" --text="Enter SQL Query (select * from table, show tables, etc):")
        [[ -z "$query" ]] && break

        # Send to helper for processing
        local result=$(process_sql_command "$query" "$CURRENT_DB_PATH")
        local status=$?

        if [[ $status -eq 0 ]]; then
            zenity --info --text="$result"
        elif [[ $status -eq 1 ]]; then
            zenity --error --text="$result"
        elif [[ $status -eq 2 ]]; then
            # Special return codes for data display
            if [[ "$result" == "LIST_DBS" ]]; then
                gui_connect_database # Just re-use the list view
            elif [[ "$result" == "LIST_TABLES" ]]; then
                zenity --list --column="Tables" $(get_tables_list "$CURRENT_DB_PATH")
            elif [[ "$result" == SELECT_DATA* ]]; then
                local table_n=$(echo "$result" | awk '{print $2}')
                # Quick hack to reuse select gui logic, but targeted
                local meta="$CURRENT_DB_PATH/$table_n.meta"
                local zen_cols=()
                while IFS=: read -r col dtype extra; do zen_cols+=(--column="$col"); done < "$meta"
                local d=$(tr ':' '\n' < "$CURRENT_DB_PATH/$table_n.data")
                zenity --list --title="$table_n" "${zen_cols[@]}" $d
            fi
        fi
    done
}
gui_main_sql_shell() {
    while true; do
        # We show "DBMS" in the prompt to indicate we are at the root level
        local query=$(zenity --entry --title="DBMS Root SQL Console" \
            --text="Enter SQL (e.g., CREATE DATABASE school; USE school;):")
        
        [[ -z "$query" ]] && break

        # Call the parser from helpers.sh
        local response=$(process_sql_command "$query" "$CURRENT_DB_PATH")
        IFS='|' read -r action arg1 arg2 arg3 arg4 <<< "$response"

        case "$action" in
            "LIST_DBS")
                zenity --info --title="Databases" --text="$(ls -F $DB_ROOT | grep / | tr -d '/')"
                 ;;
            "CREATE_DB")
                # Logic to physically create the folder
                if [[ -n "$arg1" ]]; then
                    mkdir -p "$DB_ROOT/$arg1" && zenity --info --text="Database '$arg1' created via SQL."
                fi ;;
            
            "DROP_DB")
    if [ -d "$DB_ROOT/$arg1" ]; then
        # Ask for confirmation first
        if zenity --question --text="Are you sure you want to PERMANENTLY delete database '$arg1'?"; then
            rm -rf "$DB_ROOT/$arg1"
            
            # CRITICAL: If we just dropped the DB we were using, reset the paths
            if [[ "$CURRENT_DB_NAME" == "$arg1" ]]; then
                CURRENT_DB_NAME=""
                CURRENT_DB_PATH=""
            fi
            
            zenity --info --text="Database '$arg1' and all its tables deleted."
        fi
    else
        zenity --error --text="Error: Database '$arg1' does not exist in $DB_ROOT."
    fi ;;

            "USE_DB")
    if [ -d "$DB_ROOT/$arg1" ]; then
        CURRENT_DB_NAME="$arg1"
        CURRENT_DB_PATH="$DB_ROOT/$arg1"
        export CURRENT_DB_NAME  # Export to ensure sub-shells see it
        export CURRENT_DB_PATH
        
        zenity --info --text="Connected to '$arg1'."
        table_menu 
        # After table_menu finishes (Back is pressed), we stay in the loop 
        # to allow more root commands or Exit.
    else
        zenity --error --text="Database '$arg1' not found."
    fi ;;

            "ERROR")
                zenity --error --text="$arg1" ;;
            
            *)
                zenity --error --text="Command not allowed at Root level. Connect to a DB first." ;;
        esac
    done
}
gui_sql_shell() {
    # Ensure we are actually in a database before starting
    if [[ -z "$CURRENT_DB_PATH" ]]; then
        zenity --error --text="No database selected! Please USE a database first."
        return
    fi

    while true; do
        local query=$(zenity --entry --title="SQL Console - $CURRENT_DB_NAME" --text="Enter SQL Command:")
        [[ -z "$query" ]] && break

        local response=$(process_sql_command "$query" "$CURRENT_DB_PATH")
        IFS='|' read -r action arg1 arg2 arg3 arg4 <<< "$response"

        case "$action" in
            "SELECT_TABLE")
                if [[ -f "$CURRENT_DB_PATH/$arg1.meta" ]]; then
                    gui_select_logic "$arg1"
                else
                    zenity --error --text="Table '$arg1' not found."
                fi ;;

            "CREATE_TABLE")
    # 1. Critical Check: Is the Database Path set and does the folder exist?
    if [[ -z "$CURRENT_DB_PATH" || ! -d "$CURRENT_DB_PATH" ]]; then
        zenity --error --text="Error: No active database. Use 'USE database_name' first."
    
    # 2. Argument Check: Did the parser actually find a table name?
    elif [[ -z "$arg1" ]]; then
        zenity --error --text="SQL Error: Invalid Table Name."

    # 3. Duplicate Check: Does the meta file already exist?
    elif [[ -f "$CURRENT_DB_PATH/$arg1.meta" ]]; then
         zenity --error --text="SQL Error: Table '$arg1' already exists."
    
    else
         # 4. Execution: Create the files
         # tr ',' '\n' turns "id:int,name:str" into rows for the meta file
         echo "$arg2" | tr ',' '\n' > "$CURRENT_DB_PATH/$arg1.meta" 2>/dev/null
         touch "$CURRENT_DB_PATH/$arg1.data" 2>/dev/null
         
         # 5. Success Check: Verify files were actually written
         if [[ -f "$CURRENT_DB_PATH/$arg1.meta" ]]; then
             zenity --info --text="Table '$arg1' created successfully in $CURRENT_DB_NAME."
         else
             zenity --error --text="System Error: Could not write to $CURRENT_DB_PATH. Check folder permissions."
         fi
    fi ;;

            "LIST_TABLES")
                # Direct logic to list files removing extensions
                local tables=$(ls "$CURRENT_DB_PATH"/*.meta 2>/dev/null | xargs -n 1 basename | sed 's/\.meta//')
                if [[ -z "$tables" ]]; then
                    zenity --info --text="No tables found in $CURRENT_DB_NAME."
                else
                    zenity --list --title="Tables" --column="Table Name" $tables
                fi ;;

            "INSERT_TABLE")
                if [[ -f "$CURRENT_DB_PATH/$arg1.data" ]]; then
                    local row=$(echo "$arg2" | tr ',' ':')
                    echo "$row" >> "$CURRENT_DB_PATH/$arg1.data"
                    zenity --info --text="Data inserted."
                else
                    zenity --error --text="Table '$arg1' does not exist."
                fi ;;

            "DELETE_RECORD")
                if [[ -f "$CURRENT_DB_PATH/$arg1.data" ]]; then
                    # Escaping the variable for sed
                    sed -i "/^$arg2:/d" "$CURRENT_DB_PATH/$arg1.data"
                    zenity --info --text="Record with ID $arg2 deleted."
                fi ;;

            "UPDATE_RECORD")
                # arg1=table, arg2=pk, arg3=col_idx, arg4=val
                if [[ -f "$CURRENT_DB_PATH/$arg1.data" ]]; then
                    # Uses a temp file to safely update
                    awk -v pk="$arg2" -v col="$arg3" -v val="$arg4" -F: 'BEGIN {OFS=":"} {if ($1 == pk) $col = val; print $0}' "$CURRENT_DB_PATH/$arg1.data" > "$CURRENT_DB_PATH/tmp.data" && mv "$CURRENT_DB_PATH/tmp.data" "$CURRENT_DB_PATH/$arg1.data"
                    zenity --info --text="Record $arg2 updated."
                fi ;;

            "DROP_TABLE")
                rm -f "$CURRENT_DB_PATH/$arg1.meta" "$CURRENT_DB_PATH/$arg1.data"
                zenity --info --text="Table '$arg1' dropped." ;;

            "ERROR")
                zenity --error --text="$arg1" ;;
        esac
    done
}
# The actual viewing logic
gui_select_logic() {
    local t_name="$1"
    local meta="$CURRENT_DB_PATH/$t_name.meta"
    local data="$CURRENT_DB_PATH/$t_name.data"
    local zen_cols=()
    while IFS=: read -r col dtype extra; do zen_cols+=(--column="$col"); done < "$meta"
    local display_data=$(tr ':' '\n' < "$data")
    zenity --list --title="Data: $t_name" "${zen_cols[@]}" $display_data --width=600 --height=400
}
# --- MENUS ---

table_menu() {
    while true; do
        local ans=$(zenity --list --title="Manage Tables - DB: $CURRENT_DB_NAME" \
            --width=400 --height=450 \
            --column="Action" --column="Description" \
            "Show Tables" "List all tables in this database" \
            "Create Table" "Define a new table schema" \
            "Insert Data" "Add a new record to a table" \
            "Select Data" "View records in a spreadsheet grid" \
            "Update Data" "Modify an existing record" \
            "Delete Data" "Remove a record by Primary Key" \
            "Drop Table" "Permanently delete a table" \
            "SQL Console" "Run manual SQL queries" \
            "Back" "Return to the main menu")

        [[ -z "$ans" || "$ans" == "Back" ]] && break

        case "$ans" in
            "Show Tables") list_tables ;; # Calls the list logic from main.sh
            "Create Table") gui_create_table ;;
            "Insert Data") gui_insert ;;
            "Select Data") gui_select ;;
            "Update Data") gui_update_record ;; # New function
            "Delete Data") gui_delete_record ;; # New function
            "Drop Table") gui_drop_table ;;     # New function
            "SQL Console") gui_sql_shell ;;     # Your SQL Terminal
        esac
    done
}
main_menu() {
    while true; do
        local choice=$(zenity --list --title="Bash DBMS" --column="Action" \
            "Create Database" "Connect to Database" "Drop Database" "SQL Root Shell" "Exit")
        case "$choice" in
            "Create Database") gui_create_database ;;
            "Connect to Database") gui_connect_database ;;
            "Drop Database") gui_drop_database ;;
            "SQL Root Shell") gui_main_sql_shell ;;
            "Exit"|*) exit 0 ;;
        esac
    done
}

main_menu
