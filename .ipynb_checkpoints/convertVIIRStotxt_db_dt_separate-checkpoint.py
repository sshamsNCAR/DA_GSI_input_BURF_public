# input a wrf file and VIIRS Deep Blue and Dark Target files to create separate text files of AOD data
# the WRF file provides the spatial domain
# Deep Blue and Dark Target products will be saved in separate files with 'db', 'dt', and 'water' tags
# This script processes VIIRS Deep Blue (DB) and Dark Target (DT) aerosol optical depth (AOD) data, extracting valid pixels within a WRF domain and saving them to separate text files for downstream assimilation or analysis.

# ## Features
# - Reads VIIRS DB and DT files for a specified date range and spatial domain.
# For ocean pixels: Only use DT (Dark Target) data, never DB (Deep Blue) no sealand flag
# For land pixels where both DT and DB exist: Only use DB, ignore DT.
# No overlap in the aggregated text files: Each lat/lon/time appears only once, with the correct priority.



# - Outputs three separate text files per day:
#   - Deep Blue (DB) AOD: `nnr_001.MYD04_L2a.land_db.<YYYYMMDD>_1200z.txt`
#   - Dark Target (DT) AOD: `nnr_001.MYD04_L2a.land_dt.<YYYYMMDD>_1200z.txt`
#   - Water (Ocean + Inland Water from DT): `nnr_001.MOD04_L2a.ocean.<YYYYMMDD>_1200z.txt`
# - Water file uses the `Land_sea_Flag` from DT data (0=Ocean).
# - Optionally generates debug plots for each product.


import numpy as np
from os.path import join
from os import listdir
from datetime import datetime
from netCDF4 import Dataset
import glob
import matplotlib.pyplot as plt
import warnings
import yaml

warnings.filterwarnings("ignore",category =RuntimeWarning)



# --- Load configuration from YAML file ---
with open('viirs_config.yaml', 'r') as f:
    config = yaml.safe_load(f)

year = config['year']              # 4 digit year
startday = config['startday']      # Julian start day
endday = config['endday']          # Julian end day
path_viirs = config['path_viirs']  # path to VIIRS input data. assumed to be in a same directory Julian days
wrf_file = config['wrf_file']      # path to WRF file, this takes spatial domain info
path_out = config['path_out']      # output path for images and text files output
doplot = config.get('doplot', False) # plot DB, DT, and merged products for debugging information? (this slows it down a lot)
prefix = config['prefix']          # prefix for input files ex: AERDB_L2_VIIRS_SNPP.A (Deep Blue)
prefixdt = config['prefixdt']      # prefix for input files ex: AERDT_L2_VIIRS_SNPP.A (Dark Target)

def check_for_partial_filename(directory, partial_filename):
    pattern = join(directory, f"*{partial_filename}*")
    files = glob.glob(pattern)
    if len(files) == 1:
        return True, files
    elif len(files) > 1:
        print('Error: Multiple files found for glab: {}'.format(partial_filename))
        return False, files
    elif len(files) == 0:
        return False, files

def merge_sort_unique(list1, list2):
    merged_list = list1 + list2
    unique_list = []
    seen = set()
    for item in merged_list:
        if item not in seen:
            unique_list.append(item)
            seen.add(item)
    return unique_list

def openDB(inputfile,minlat,maxlat,minlon,maxlon):
    ncfile = Dataset(inputfile) 
    dbdata = ncfile.variables['Aerosol_Optical_Thickness_550_Land_Ocean_Best_Estimate'][:]
    dblat = ncfile.variables['Latitude'][:]
    dblon = ncfile.variables['Longitude'][:]
    indxlon = np.where(np.logical_and(dblon[0, :] >= minlon, dblon[0, :] <= maxlon))
    indxlat = np.where(np.logical_and(dblat[:, 0] >= minlat, dblat[:, 0] <= maxlat))
    dbdata_mask = (
        (dblat >= minlat) & (dblat <= maxlat) &
        (dblon >= minlon) & (dblon <= maxlon) &
        (dbdata > 0) & (~np.isnan(dbdata))
    )
    hits = dbdata_mask.astype('int64')
    data = np.where(hits == 1, dbdata, np.nan)
    return indxlon, indxlat, dblat, dblon, data, hits

def openDT(inputfile,minlat,maxlat,minlon,maxlon):
    ncfile = Dataset(inputfile)
    dtdata = ncfile.groups['geophysical_data'].variables['Optical_Depth_Land_And_Ocean'][:]
    dtlat = ncfile.groups['geolocation_data'].variables['latitude'][:]
    dtlon = ncfile.groups['geolocation_data'].variables['longitude'][:]
    land_sea_flag = ncfile.groups['geophysical_data'].variables['Land_Sea_Flag'][:]
    indxlondt = np.where(np.logical_and(dtlon[0, :] >= minlon, dtlon[0, :] <= maxlon))
    indxlatdt = np.where(np.logical_and(dtlat[:, 0] >= minlat, dtlat[:, 0] <= maxlat))
    dtdata_mask = (
        (dtlat >= minlat) & (dtlat <= maxlat) &
        (dtlon >= minlon) & (dtlon <= maxlon) &
        (dtdata > 0) & (~np.isnan(dtdata))
    )
    hits = dtdata_mask.astype('int64')
    data = np.where(hits == 1, dtdata, np.nan)
    # Only mark as water if Land_Sea_Flag==0 and dtdata > 0 and not NaN
    water_mask = (land_sea_flag == 0) & (~np.isnan(dtdata))
    land_mask = (land_sea_flag >= 1)  & (~np.isnan(dtdata))# land is 1, coast is 2
    water_data = np.where(water_mask, dtdata, np.nan)
    return indxlondt, indxlatdt, dtlat, dtlon, data, hits, water_data, water_mask, land_mask

def plot(data,time,name,path_out):
    plt.clf()
    plt.pcolor(data,cmap='jet')
    plt.colorbar()
    plt.title(name)
    plt.savefig(join(path_out,'{}_{}.png'.format(name,time)))

print('Checking wrfinput file: {}'.format(wrf_file))
ncfile = Dataset(wrf_file)
lats = ncfile.variables['XLAT'][:]
lons = ncfile.variables['XLONG'][:]
maxlat = lats.max().max()
minlat = lats.min().min()
maxlon = lons.max().max()
minlon = lons.min().min()
print('WRF Domiain Coords (maxlat,minlat,maxlon,minlon): {}, {}, {}, {}'.format(maxlat,minlat,maxlon,minlon))

satday = startday
while satday <= endday:
    inputpath = path_viirs
    dbprefixyearday = prefix + str(year) + str(satday)
    dtprefixyearday = prefixdt + str(year) + str(satday)
    times = []
    timesdt = []
    filelist = []
    filelistdt = []
    for file in listdir(inputpath):
        if dbprefixyearday in file:
            times.append(file[21:33])
            filelist.append(file)
        if dtprefixyearday in file:
            timesdt.append(file[21:33])
            filelistdt.append(file)
    masterlist = merge_sort_unique(times,timesdt)
    print('Times found: {}'.format(masterlist))
    dstr = str(year) + str(satday)
    outfile_db = join(path_out, 'nnr_001.MYD04_L2a.land_db.{}_1200z.txt'.format(dstr))
    outfile_dt = join(path_out, 'nnr_001.MYD04_L2a.land_dt.{}_1200z.txt'.format(dstr))
    outfile_water = join(path_out, 'nnr_001.MYD04_L2a.ocean.{}_1200z.txt'.format(dstr))
    print('Output files: {}, {}, {}'.format(outfile_db, outfile_dt, outfile_water))
    with open(outfile_db, 'w') as log_db, open(outfile_dt, 'w') as log_dt, open(outfile_water, 'w') as log_water:
        for time in masterlist:
            print('Checking time: {}'.format(time))
            file_db = prefix + time
            file_dt = prefixdt + time
            checkdb, filedb = check_for_partial_filename(inputpath, file_db)
            checkdt, filedt = check_for_partial_filename(inputpath, file_dt)

            # Always attempt to read both DB and DT; skip if either is missing
            if not (checkdb and checkdt):
                print(f"Skipping time {time}: DB or DT file missing.")
                continue

            # Read DB and DT
            try:
                _, _, lat, lon, dbdata, dbhits = openDB(join(inputpath, filedb[0]), minlat, maxlat, minlon, maxlon)
                _, _, dtlat, dtlon, dtdata, dthits, water_data, water_mask, land_mask = openDT(join(inputpath, filedt[0]), minlat, maxlat, minlon, maxlon)
            except Exception as e:
                print(f"Error reading files for time {time}: {e}")
                continue

            # Prepare masks and priority
            dbhits = dbhits * (~water_mask)
            dthits = dthits * land_mask * (np.isnan(dbdata))  # Keep DT only where DB is NaN and on land

            # Write DB output   
            if dbhits.sum() > 0:
                filedate = datetime.strptime(time, '%Y%j.%H%M')
                filedate_str = datetime.strftime(filedate, '%Y-%m-%d %H:%M:%S')
                for j in range(dbhits.shape[0]):
                    for i in range(dbhits.shape[1]):
                        if dbhits[j, i] == 1 and dbdata[j, i] > -1:
                            log_db.write('{}  {:07.3f} {:06.3f} {:06.4f}\n'.format(filedate_str, lon[j, i], lat[j, i], dbdata[j, i]))
                if doplot:
                    name = 'db'
                    plot(dbdata, time, name, path_out)

            # Write DT output (land only)
            if dthits.sum() > 0:
                filedate = datetime.strptime(time, '%Y%j.%H%M')
                filedate_str = datetime.strftime(filedate, '%Y-%m-%d %H:%M:%S')
                for j in range(dthits.shape[0]):
                    for i in range(dthits.shape[1]):
                        # Only write land pixels to DT file (after DB masking)
                        if dthits[j, i] == 1 and dtdata[j, i] > -1 :
                            log_dt.write('{}  {:07.3f} {:06.3f} {:06.4f}\n'.format(filedate_str, dtlon[j, i], dtlat[j, i], dtdata[j, i]))
                if doplot:
                    name = 'dt'
                    plot(dtdata * land_mask, time, name, path_out)

            # Write water output (independent of dthits.sum())
            filedate = datetime.strptime(time, '%Y%j.%H%M')
            filedate_str = datetime.strftime(filedate, '%Y-%m-%d %H:%M:%S')
            for j in range(water_mask.shape[0]):
                for i in range(water_mask.shape[1]):
                    if water_mask[j, i] and water_data[j, i] > -1:
                        log_water.write('{}  {:07.3f} {:06.3f} {:06.4f}\n'.format(filedate_str, dtlon[j, i], dtlat[j, i], water_data[j, i]))
            if doplot:
                name = 'water'
                plot(water_data, time, name, path_out)
    satday += 1