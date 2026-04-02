#!/bin/bash

### STATIC VARIABLES SECTION ###
source /glade/u/home/sshams/miniconda3/bin/activate DA2024
# Requires cmrfetch to be installed -- https://github.com/bmflynn/cmrfetch/releases]
SCRIPT_PATH=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CMRFETCH="${SCRIPT_PATH}/cmrfetch"
# requires ~/.netrc file exists and contains NASA Earthdata authentication credentials

# declare -a MODIS_PREFIXES=("MOD04_L2" "MYD04_L2") # Terra, Aqua
# declare -a MODIS_CONCEPT_IDS=("C1443533440-LAADS" "C1443533683-LAADS") # Terra, Aqua
# declare -a VIIRS_PREFIXES=("AERDB_L2_VIIRS_SNPP" "AERDT_L2_VIIRS_SNPP" "AERDB_L2_VIIRS_NOAA20" "AERDT_L2_VIIRS_NOAA20")
# declare -a VIIRS_CONCEPT_IDS=("C2600303218-LAADS" "C2771506686-LAADS" "C2600305692-LAADS" "C2772641628-LAADS")

# Define different directories



INGEST_DIR=${SCRIPT_PATH}/data-ingest
mkdir -p "$INGEST_DIR"

# processing vars

EOSDIS_CONFIG_FILE=${SCRIPT_PATH}/eosdis_download_config.yaml


# Read subregion and flags from YAML config
get_yaml_val() {
    grep "^\s*$1:" "$EOSDIS_CONFIG_FILE" | awk '{print $2}'
}

get_yaml_flag() {
    val=$(grep "^$1:" "$EOSDIS_CONFIG_FILE" | awk '{print $2}')
    if [[ "$val" == "1" ]]; then
        echo 1
    else
        echo 0
    fi
}

get_yaml_list() {
    grep "^$1:" "$EOSDIS_CONFIG_FILE" | awk -F ':' '{print $2}' | tr -d ' ' | tr ',' ' '
}

LEFT_LON=$(get_yaml_val LEFT_LON)
BOTTOM_LAT=$(get_yaml_val BOTTOM_LAT)
RIGHT_LON=$(get_yaml_val RIGHT_LON)
TOP_LAT=$(get_yaml_val TOP_LAT)

DOWNLOAD_MODIS=$(get_yaml_flag DOWNLOAD_MODIS)
DOWNLOAD_VIIRS=$(get_yaml_flag DOWNLOAD_VIIRS)

# Define MODIS and VIIRS product dictionaries (associative arrays)
declare -A MODIS_PRODUCTS
MODIS_PRODUCTS=(
    [MOD04_L2]="C1443533440-LAADS"
    [MYD04_L2]="C1443533683-LAADS"
)

declare -A VIIRS_PRODUCTS
VIIRS_PRODUCTS=(
    [AERDB_L2_VIIRS_SNPP]="C2600303218-LAADS"
    [AERDT_L2_VIIRS_SNPP]="C2771506686-LAADS"
    [AERDB_L2_VIIRS_NOAA20]="C2600305692-LAADS"
    [AERDT_L2_VIIRS_NOAA20]="C2772641628-LAADS"
)

MODIS_PRODUCT_NAMES=( $(get_yaml_list MODIS_PRODUCTS) )
VIIRS_PRODUCT_NAMES=( $(get_yaml_list VIIRS_PRODUCTS) )

# Build concept ID arrays from product names
MODIS_CONCEPT_IDS=()
for pname in "${MODIS_PRODUCT_NAMES[@]}"; do
    cid="${MODIS_PRODUCTS[$pname]}"
    if [ -n "$cid" ]; then
        MODIS_CONCEPT_IDS+=("$cid")
    fi
done

VIIRS_CONCEPT_IDS=()
for pname in "${VIIRS_PRODUCT_NAMES[@]}"; do
    cid="${VIIRS_PRODUCTS[$pname]}"
    if [ -n "$cid" ]; then
        VIIRS_CONCEPT_IDS+=("$cid")
    fi
done

BASE_CMD="${CMRFETCH} granules --bounding-box ${LEFT_LON},${BOTTOM_LAT},${RIGHT_LON},${TOP_LAT}"

### END STATIC VARIABLES SECTION ###


### SET DATES SECTION ###

# Define the start date
START_YEAR=${1:-$(date -u +%Y)}    # first argument
### END SET DATES SECTION ###


# Read start date and number of days from YAML config
get_yaml_str_val() {
    # Extract value, remove leading/trailing spaces, and strip single/double quotes
    grep "^$1:" "$EOSDIS_CONFIG_FILE" | awk -F ':' '{print $2}' | sed "s/^ *//;s/ *$//;s/^'//;s/'$//;s/^\"//;s/\"$//"
}

START_DATE_YAML=$(get_yaml_str_val start_date)
NUM_DAYS_YAML=$(get_yaml_str_val number_of_days)

# Convert start_date string (YYYY-MM-DD) to YYYYMMDD, with error checking

# Validate start_date format and extract components
if [[ "$START_DATE_YAML" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
    START_YEAR=$(echo "$START_DATE_YAML" | cut -d'-' -f1)
    START_MONTH=$(echo "$START_DATE_YAML" | cut -d'-' -f2)
    START_DAY=$(echo "$START_DATE_YAML" | cut -d'-' -f3)
    START_DATE="${START_YEAR}${START_MONTH}${START_DAY}"
else
    echo "ERROR: start_date in YAML is not in YYYY-MM-DD format: $START_DATE_YAML"
    exit 1
fi
NUM_DAYS=${NUM_DAYS_YAML:-1}

# Use YYYY-MM-DD format for date math
START_DATE_RANGE="$START_DATE_YAML"
END_DATE_RANGE=$(date -u +%Y-%m-%d -d "$START_DATE_YAML +$NUM_DAYS day") # exclusive end date


### DATE-DEPENDENT VARIABLES SECTION ### 

MODIS_DATA_DIR=${INGEST_DIR}/modis_data/${START_DATE}
VIIRS_DATA_DIR=${INGEST_DIR}/viirs_data/${START_DATE}

START_DATE_RANGE=$(date -u +%Y-%m-%d -d "$START_DATE")
END_DATE_RANGE=$(date -u +%Y-%m-%d -d "$START_DATE +$NUM_DAYS day") # exclusive end date

### END DATE-DEPENDENT VARIABLES SECTION ###

# Echo parsed date info separately
echo "LEFT_LON: $LEFT_LON"
echo "BOTTOM_LAT: $BOTTOM_LAT"
echo "RIGHT_LON: $RIGHT_LON"
echo "TOP_LAT: $TOP_LAT"
echo "DOWNLOAD_MODIS: $DOWNLOAD_MODIS"
echo "DOWNLOAD_VIIRS: $DOWNLOAD_VIIRS"
echo "MODIS_PRODUCT_NAMES: ${MODIS_PRODUCT_NAMES[*]}"
echo "VIIRS_PRODUCT_NAMES: ${VIIRS_PRODUCT_NAMES[*]}" 
echo "Parsed start_date from YAML: $START_DATE_YAML"
echo "Parsed year: $START_YEAR"
echo "Parsed month: $START_MONTH"
echo "Parsed day: $START_DAY"
echo "Parsed number_of_days: $NUM_DAYS"


### DOWNLOAD DATA SECTION ###


## MODIS SECTION ##
if [ $DOWNLOAD_MODIS -eq 1 ]; then
    for C_ID in "${MODIS_CONCEPT_IDS[@]}"; do 
    	echo "[$(date -u '+%F_%T %Z')] Downloading MODIS data ..."

        # e.g. `cmrfetch granules --bounding-box 20,-10,40,5 -c C1426436561-LANCEMODIS -t 2024-11-02,2024-11-03 --download $PWD`
        FETCH_CMD="${BASE_CMD} -c ${C_ID} -t ${START_DATE_RANGE},${END_DATE_RANGE}"
        $FETCH_CMD
        $FETCH_CMD --download ${MODIS_DATA_DIR}
    done
fi

## VIIRS SECTION ##
if [ $DOWNLOAD_VIIRS -eq 1 ]; then
     for C_ID in "${VIIRS_CONCEPT_IDS[@]}"; do 
      	echo "[$(date -u '+%F_%T %Z')] Downloading VIIRS data ..."

        # e.g. `cmrfetch granules --bounding-box 20,-10,40,5 -c C2706359459-ASIPS -t 2024-11-02,2024-11-03 --download $PWD`
        FETCH_CMD="${BASE_CMD} -c ${C_ID} -t ${START_DATE_RANGE},${END_DATE_RANGE}"
        $FETCH_CMD
        $FETCH_CMD --download ${VIIRS_DATA_DIR}
    done
fi
## END VIIRS SECTION ##

### END DOWNLOAD DATA SECTION ###





echo "[$(date -u '+%F_%T %Z')] COMPLETE"

# End of the script
exit 0
