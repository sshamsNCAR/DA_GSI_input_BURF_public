#!/bin/bash

export LD_LIBRARY_PATH=$LD_LIBRARY_PATH:../modis2bufr/modis_aod_hdf2bufr/soft/szip-2.1.1/szip/lib

#source /glade/u/apps/opt/intel/bin/iccvars.sh intel64

#source /glade/u/apps/opt/intel/bin/ifortvars.sh intel64

export JASPERINC=/glade/u/home/wrfhelp/UNGRIB_LIBRARIES/include

export JASPERLIB=/glade/u/home/wrfhelp/UNGRIB_LIBRARIES/lib

export OUTDIR="./tmp"

ulimit -s unlimited
export KMP_STACKSIZE=512M



# --- Read config from YAML using bash tools ---
config_file="viirs_config.yaml"

# Extract single values
year=$(grep "^year:" "$config_file" | awk '{print $2}')
PATH_BUF=$(grep "^path_bufr:" "$config_file" | awk '{print $2}')

# Extract month_list
month_list=$(awk '/^month_list:/ {flag=1; next} /^hour_list:/ {flag=0} flag && NF' "$config_file" | sed "s/'//g; s/- //g")
IFS=$'\n' read -d '' -r -a month_array <<< "$month_list"

# Extract hour_list
hour_list=$(awk '/^hour_list:/ {flag=1; next} /^days:/ {flag=0} flag && NF' "$config_file" | sed "s/'//g; s/- //g")
IFS=$'\n' read -d '' -r -a hour_array <<< "$hour_list"

# Extract days
days=$(awk '/^days:/ {flag=1; next} flag && NF' "$config_file" | sed "s/'//g; s/- //g")
IFS=$'\n' read -d '' -r -a days_array <<< "$days"

# Print for verification
echo "year: $year"
echo "PATH_BUF: $PATH_BUF"
echo "month_array: ${month_array[@]}"
echo "hour_array: ${hour_array[@]}"
echo "days_array: ${days_array[@]}"






# done # month

# loop over months from YAML
for month in "${month_array[@]}"
do
  for day in "${days_array[@]}"
  do
    for hour in "${hour_array[@]}"
    do
      echo "Date = ${year}-${month}-${day}_${hour}:00:00"

      for file_prefix in 'MYD04_L2' ##'MOD04_L2'
      do

      # Compute dates
      date_aux="${year}-${month}-${day} ${hour}:00:00"
      date_analysis=$(date --date "$date_aux" '+%F_%T' 2>/dev/null)
      if [ -z "$date_analysis" ]; then
        echo "Warning: Skipping invalid date $date_aux (not a real calendar day)"
        continue
      fi
      echo "Date analysis = ${date_analysis}"
      date_max=$(date --date "$date_aux  1 hour 1800 sec" '+%F_%T')
      echo "Date max = $date_max"
      date_min=$(date --date "$date_aux 1 hour ago 1800 sec ago" '+%F_%T')
      echo "Date min = $date_min"
      echo "File prefix = ${file_prefix}"

      # Change namelist
      sed -e "
       s/_TIME_ANALYSIS_/${date_analysis}/
       " -e "
       s/_TIME_MIN_/${date_min}/
       " -e "
       s/_TIME_MAX_/${date_max}/
       " -e "
       s/_FILE_PREFIX_/${file_prefix}/g
       " namelist.modis_converter_SED > tmpfile
      mv -f tmpfile namelist.modis_converter

      # run
      mkdir -p "$OUTDIR"

      # Use PATH_BUFR from YAML, go one level up and then into main
      bufr_exec="$(dirname "$PATH_BUF")/main/modis_products_to_BUFR"
      echo "Executing: $bufr_exec with namelist.modis_converter"
      "$bufr_exec" >& "${OUTDIR}/log_${file_prefix}_${date_analysis}"

      done # file_prefix
    done # hour
  done # day
done # month

