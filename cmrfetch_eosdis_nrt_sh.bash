#!/bin/bash
source /glade/u/home/sshams/miniconda3/bin/activate DA2024
### STATIC VARIABLES SECTION ###
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Requires cmrfetch to be installed -- https://github.com/bmflynn/cmrfetch/releases
CMRFETCH="${SCRIPT_DIR}/cmrfetch"
# requires ~/.netrc file exists and contains NASA Earthdata authentication credentials


# processing vars
# Define different directories



EOSDIS_CONFIG_FILE="${SCRIPT_DIR}/eosdis_download_config.yaml"

INGEST_DIR=${SCRIPT_DIR}/data-ingest
mkdir -p "$INGEST_DIR"


# Read subregion values from YAML config file (after EOSDIS_CONFIG_FILE is set)

# Read subregion values from YAML config file (YAML format: key: value)
get_yaml_val() {
    grep "^\s*$1:" "$EOSDIS_CONFIG_FILE" | awk '{print $2}'
}

LEFT_LON=$(get_yaml_val LEFT_LON)
BOTTOM_LAT=$(get_yaml_val BOTTOM_LAT)
RIGHT_LON=$(get_yaml_val RIGHT_LON)
TOP_LAT=$(get_yaml_val TOP_LAT)

# Read download flags from YAML config file (YAML format: key: value)
get_yaml_flag() {
    val=$(grep "^$1:" "$EOSDIS_CONFIG_FILE" | awk '{print $2}')
    if [[ "$val" == "1" ]]; then
        echo 1
    else
        echo 0
    fi
}

DOWNLOAD_MODIS=$(get_yaml_flag DOWNLOAD_MODIS)
DOWNLOAD_VIIRS=$(get_yaml_flag DOWNLOAD_VIIRS)




# Define MODIS and VIIRS product dictionaries (associative arrays)
declare -A MODIS_PRODUCTS
MODIS_PRODUCTS=(
    [MOD04_L2]="C1426436561-LANCEMODIS"
    [MYD04_L2]="C1426751946-LANCEMODIS"
)

declare -A VIIRS_PRODUCTS
VIIRS_PRODUCTS=(
    [AERDB_L2_VIIRS_SNPP_NRT]="C2706359459-ASIPS"
    [AERDT_L2_VIIRS_SNPP_NRT]="C2812412751-ASIPS"
    [AERDB_L2_VIIRS_NOAA20_NRT]="C2706369224-ASIPS"
    [AERDT_L2_VIIRS_NOAA20_NRT]="C2812413911-ASIPS"
)

# Read product names from YAML config (comma-separated list, e.g. MOD04_L2,MYD04_L2)
get_yaml_list() {
    grep "^$1:" "$EOSDIS_CONFIG_FILE" | awk -F ':' '{print $2}' | tr -d ' ' | tr ',' ' '
}

MODIS_PRODUCT_NAMES=( $(get_yaml_list MODIS_PRODUCTS) )
VIIRS_PRODUCT_NAMES=( $(get_yaml_list VIIRS_PRODUCTS) )

# printing the varible that are read
echo "LEFT_LON: $LEFT_LON"
echo "BOTTOM_LAT: $BOTTOM_LAT"
echo "RIGHT_LON: $RIGHT_LON"
echo "TOP_LAT: $TOP_LAT"
echo "DOWNLOAD_MODIS: $DOWNLOAD_MODIS"
echo "DOWNLOAD_VIIRS: $DOWNLOAD_VIIRS"
echo "MODIS_PRODUCT_NAMES: ${MODIS_PRODUCT_NAMES[*]}"
echo "VIIRS_PRODUCT_NAMES: ${VIIRS_PRODUCT_NAMES[*]}"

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
START_MONTH=${2:-$(date -u  +%m)}  # second argument
START_DAY=${3:-$(date -u +%d)}     # third argument

if [[ ${#START_YEAR} -eq 2 ]]; then
    START_YEAR=$(date -u +%Y -d "$START_YEAR-$START_MONTH-$START_DAY")
elif [[ ${#START_YEAR} -ne 4 ]]; then
    echo "invalid START_YEAR: $START_YEAR; please use the 4 digit START_YEAR"
    exit 1
fi

START_MONTH=$((10#$START_MONTH))
if [[ ${#START_MONTH} -gt 2 ]]; then
    echo "invalid START_MONTH: $START_MONTH; please use the 2 digit START_MONTH"
    exit 1
else
    START_MONTH=$(printf "%02d" "$START_MONTH")
fi

START_DAY=$((10#$START_DAY))
if [[ ${#START_DAY} -gt 2 ]]; then
    echo "invalid START_DAY: $START_DAY; please use the 2 digit START_DAY"
    exit 1
else
    START_DAY=$(printf "%02d" "$START_DAY")
fi

START_DATE=${START_YEAR}${START_MONTH}${START_DAY}
echo "[$(date -u '+%F_%T %Z')] START_DATE: ${START_DATE}"

### END SET DATES SECTION ###


### DATE-DEPENDENT VARIABLES SECTION ### 

MODIS_DATA_DIR=${INGEST_DIR}/modis_data/${START_DATE}
VIIRS_DATA_DIR=${INGEST_DIR}/viirs_data/${START_DATE}

START_DATE_RANGE=$(date -u +%Y-%m-%d -d "$START_DATE")
END_DATE_RANGE=$(date -u +%Y-%m-%d -d "$START_DATE +1 day") # exclusive end date

### END DATE-DEPENDENT VARIABLES SECTION ###


### DOWNLOAD DATA SECTION ###

## MODIS SECTION ##
if [ "$DOWNLOAD_MODIS" -eq 1 ]; then
    for C_ID in "${MODIS_CONCEPT_IDS[@]}"; do 
    	echo "[$(date -u '+%F_%T %Z')] Downloading MODIS data ..."

        # e.g. `cmrfetch granules --bounding-box 20,-10,40,5 -c C1426436561-LANCEMODIS -t 2024-11-02,2024-11-03 --download $PWD`
        FETCH_CMD="${BASE_CMD} -c ${C_ID} -t ${START_DATE_RANGE},${END_DATE_RANGE}"
        $FETCH_CMD
        $FETCH_CMD --download ${MODIS_DATA_DIR}
    done
fi

## VIIRS SECTION ##
if [ "$DOWNLOAD_VIIRS" -eq 1 ]; then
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
