function buildingsTable = process_osm_buildings(buildingsTable)
    % PROCESS_OSM_BUILDINGS Cleans and enriches OSM data
    % Input: The raw ROI.buildings table
    % Output: The table with 'Height', 'Material', 'Color', and 'building_levels' added.

    fprintf("Processing building data (Extraction & Heuristics)...\n");
    % --- 0. NEW: REMOVE NON-BUILDINGS (ZONES/PARKS) ---
    % This prevents "land use" polygons from covering your roads
    if ismember('building', buildingsTable.Properties.VariableNames)
        % Keep only rows where the 'building' tag is NOT missing or empty
        validBldgs = ~ismissing(buildingsTable.building) & (buildingsTable.building ~= "");
        buildingsTable = buildingsTable(validBldgs, :);
        fprintf("Filtered out non-building polygons. Remaining: %d\n", height(buildingsTable));
    end
    % --------------------------------------------------    

    % 1. VALIDATION: Check if the dictionary column exists
    if ~ismember('other_tags_dictionary', buildingsTable.Properties.VariableNames)
        warning("No 'other_tags_dictionary' found. Returning original table.");
        return;
    end

    numB = height(buildingsTable);
    
    % Initialize arrays (NaN for numbers, strings for text)
    extractedLevels = NaN(numB, 1);
    extractedHeight = NaN(numB, 1);
    extractedMaterial = strings(numB, 1); 
    extractedColors = strings(numB, 1);
    
    % Get building types for guessing (e.g., 'shrine', 'apartments')
    buildingTypes = string(buildingsTable.building);
    
    % --- MAIN LOOP ---
    for i = 1:numB
        % A. SAFE UNPACK: Handle Cell Array vs Direct Dictionary
        rawVal = buildingsTable.other_tags_dictionary(i);
        if iscell(rawVal)
            dict = rawVal{1}; 
        else
            dict = rawVal;    
        end
        
        % B. SKIP INVALID DICTIONARIES
        if ~isa(dict, 'dictionary') && ~isa(dict, 'containers.Map')
            continue; 
        end
        
        % C. EXTRACT LEVELS (Check 'building:levels' and 'levels')
        if isKey(dict, "building:levels")
            extractedLevels(i) = str2double(dict("building:levels"));
        elseif isKey(dict, "levels")
             extractedLevels(i) = str2double(dict("levels"));
        end
        
        % D. EXTRACT HEIGHT (Explicit data)
        if isKey(dict, "height")
             val = dict("height");
             % Remove 'm' if present (e.g. "30m" -> 30)
             extractedHeight(i) = str2double(erase(val, "m"));
        end
        
        % E. EXTRACT MATERIAL (Check 'building:material' and 'material')
        if isKey(dict, "building:material")
            extractedMaterial(i) = dict("building:material");
        elseif isKey(dict, "material")
            extractedMaterial(i) = dict("material");
        end
        
        % F. HEURISTIC RULES (Fill Gaps with Height Logic)
        if extractedMaterial(i) == "" || ismissing(extractedMaterial(i))
            
            % NEW: Use Height to diversify materials
            currentH = extractedHeight(i);
            
            % Heuristic: Taller than 40m -> Glass, Small -> Concrete
            if ~isnan(currentH) && currentH > 40
                extractedMaterial(i) = "glass";
            elseif ~isnan(currentH) && currentH < 6
                 % Optional: Make small houses 'wood' for contrast
                 extractedMaterial(i) = "concrete"; 
            else
                % Use your existing type-based logic for the rest
                switch lower(buildingTypes(i))
                    case {'shrine', 'temple'}
                        extractedMaterial(i) = "wood";
                    otherwise
                        extractedMaterial(i) = "concrete"; 
                end
            end
        end
        
        % G. ASSIGN COLORS
        switch lower(extractedMaterial(i))
            case "wood",     extractedColors(i) = "#8B4513"; % Saddle Brown
            case "glass",    extractedColors(i) = "#ADD8E6"; % Light Blue
            case "brick",    extractedColors(i) = "#B22222"; % Firebrick Red
            case "concrete", extractedColors(i) = "#808080"; % Gray
            otherwise,       extractedColors(i) = "#808080"; % Default Gray
        end
    end
    
    % --- APPLY UPDATES TO TABLE ---
    buildingsTable.building_levels = extractedLevels;
    buildingsTable.Material = extractedMaterial;
    buildingsTable.Color = extractedColors;
    
    % --- FINAL HEIGHT LOGIC ---
    % 1. Use explicit height if found
    finalHeight = extractedHeight;
    
    % 2. If explicit height missing, use levels * 3m
    missingH = isnan(finalHeight);
    if any(missingH)
        % Use extracted levels, default to 2 floors if levels are also missing
        levels = extractedLevels(missingH);
        levels(isnan(levels)) = 2; 
        finalHeight(missingH) = levels * 3;
    end
    
    buildingsTable.Height = finalHeight;

    % ADD THIS LINE: Convert material to categorical for correct plotting
    buildingsTable.Material = categorical(buildingsTable.Material);
    
    fprintf("Data Processing Complete: Assigned materials to %d buildings.\n", numB);
end