%RegionOfInterest Class for managing and analyzing a geographic region of interest
%
%   The RegionOfInterest class defines a geographic area and provides
%   functionality to load building data, generate random drop points
%   avoiding buildings, and visualize the region and associated data.
%
%   obj = RegionOfInterest(filename, latroi, lonroi)
%       Constructs a RegionOfInterest object using a building data file
%       and a bounding box defined by latitude and longitude vectors.
%
%   Inputs:
%       filename - Path to a geospatial file containing building data.
%       latroi   - Vector of latitudes defining the region of interest.
%       lonroi   - Vector of longitudes defining the region of interest.
%
%   Properties:
%       AreaOfInterest   - Polygon defining the area or region of interest.
%       baseMapName      - Name of the basemap used for visualization.
%       buildings        - Geospatial table of all buildings.
%       buildingsAOI     - Subset of buildings within the area of interest (AOI).
%
%   Methods:
%
%   GenerateRandomDrops(numDrops)
%       Generates numDrops random latitude/longitude points within the
%       area of interest, avoiding buildings. Returns a matrix of size
%       numDrops x 2 with [lat, lon] coordinates.
%
%   isIndoor(latPt, lonPt)
%       Checks whether the given latitude/longitude points fall inside
%       any building within the area of interest. Returns a logical matrix
%       of size [numBuildings x numPoints].
%
%   plotMap(displayAOI)
%       Displays the map with buildings and optionally the area of interest.
%
%   plotMap(displayAOI, ptsToDisplay)
%       Displays the map with buildings, AOI, and a set of points.
%       ptsToDisplay is a matrix of size N x 2 with [lat, lon] coordinates.
%
%   plotMap(displayAOI, ptsToDisplay, SINR, BSLatLon)
%       Displays the map with buildings, AOI, and user equipment (UE)
%       locations (ptsToDisplay) color-coded by SINR values. Also plots
%       the base station specified by BSLatLon.
%
%   plotMap(displayAOI, ptsToDisplay, SINR, BSLatLon, interfBSLatLon)
%       Displays the map with buildings, AOI, UE locations colour-coded by
%       SINR values, the base station (located at BSLatLon), and
%       interfering base stations (located at interfBSLatLon).

%   Copyright 2025 The MathWorks, Inc.

classdef RegionOfInterest

    properties
        AreaOfInterest
        buildings  % Moved here so we can read .Material in the main script
    end

    properties (Access=protected)
        baseMapName
        %buildings
        buildingsAOI
    end

    methods

        function obj = RegionOfInterest(filename,latroi,lonroi)
            % Construct an instance of this class

            obj.AreaOfInterest = aoiquad(latroi,lonroi);
            % Buildings into table of geopolyshapes
            %obj.buildings = readgeotable(filename,Layer="buildingparts");
            obj.buildings = readgeotable(filename, Layer="multipolygons");
            
            % --- ADD THIS BLOCK TO REMOVE GHOST ZONES ---
            % Filter out non-buildings (Land Use, Zones, etc.) immediately so 
            % they don't block UE generation later.
            if ismember('building', obj.buildings.Properties.VariableNames)
                % Keep rows where 'building' is not empty and not missing
                validBldgs = ~ismissing(obj.buildings.building) & (obj.buildings.building ~= "");
                obj.buildings = obj.buildings(validBldgs, :);
            end
            % --------------------------------------------

            obj.baseMapName = "osm";
            url = "a.tile.openstreetmap.org/${z}/${x}/${y}.png";
            attribution = "©OpenStreetMap contributors";
            addCustomBasemap(obj.baseMapName,url,Attribution=attribution)

            % Extract Buildings Within Area of Interest (AOI)

            % Get the polygon shapes from the geospatial table. Clip the
            % shapes to the area of interest.
            shape = obj.buildings.Shape;
            clipped = geoclip(shape,obj.AreaOfInterest);

            % Find the shapes that lie entirely or partially within the AOI by using logical
            % indexing. When a polygon shape lies completely outside the AOI, the clipped
            % shape has no coordinate data and the |NumRegions| property of the shape is |0|.
            idxInsideAOI = clipped.NumRegions > 0;

            % Create a new geospatial table that contains only the buildings that are entirely
            % or partially within the AOI.
            obj.buildingsAOI = obj.buildings(idxInsideAOI,:);

        end

        function randomDrops = GenerateRandomDrops(obj,numDrops)
            % Generate numDrops random drops(lat/lon) avoiding buildings in
            % the region of interest.
            [latlim,lonlim] = bounds(obj.AreaOfInterest);

            finished = false;
            randomDrops = zeros(numDrops,2); % lat/lon per drop
            dropPtr = 1;
            while ~finished
                x = rand(1,numDrops);
                y = rand(1,numDrops);

                dx = diff(lonlim);
                dy = diff(latlim);

                latPt = latlim(1)+dy*y; % 1st position is min lat
                lonPt = lonlim(1)+dx*x; % 1st position is min lon

                arePointsInterior = obj.isIndoor(latPt,lonPt);
                tmpPts = [latPt.' lonPt.'];
                tmpPts(any(arePointsInterior,1),:) = [];
                neededPts = numDrops - (dropPtr-1);
                if size(tmpPts,1)<neededPts
                    randomDrops(dropPtr:(dropPtr-1+size(tmpPts,1)),:) = tmpPts;
                    dropPtr = dropPtr+size(tmpPts,1);
                else
                    randomDrops(dropPtr:end,:) = tmpPts(1:neededPts,:);
                    finished = true;
                end
            end
        end

        function interiorPt = isIndoor(obj,latPt,lonPt)
            % lat lon points as geopointshape
            tmpPts = geopointshape(latPt,lonPt);

            % Plot random points in map
            interiorPt = zeros(height(obj.buildingsAOI),length(tmpPts),'logical');
            for row = 1:height(obj.buildingsAOI)
                bldg = obj.buildingsAOI.Shape(row);
                interiorPt(row,:) = isinterior(bldg,tmpPts);
            end
        end

        % Display map
        function plotMap(obj,displayAOI,varargin)
            % plotMap(obj,displayAOI)
            %
            % plotMap(obj,displayAOI,ptsToDisplay): displays ptsToDisplay
            % on map. ptsToDisplay is a matrix of size NumPtsToDisplayx2,
            % where the two columns represent lat and lon
            %
            % plotMap(obj,displayAOI,ptsToDisplay,MCS,BSLatLon): displays
            % the UE locations with the MCS color coded. It also displays
            % the BS location
            figure
            geobasemap(obj.baseMapName)
            geoplot(obj.buildings,FaceColor="#808080",FaceAlpha=1)
            geotickformat dd
            if displayAOI
                hold on
                geoplot(obj.AreaOfInterest,FaceColor="m",FaceAlpha=0.2,EdgeColor="m",LineWidth=1)
            end
            switch nargin
                case 3 % plotMap(obj,displayAOI,ptsToDisplay)
                    pltsToDisplay = varargin{1};
                    tmpPts = geopointshape(pltsToDisplay(:,1),pltsToDisplay(:,2));
                    geoplot(tmpPts,"o",MarkerFaceColor="red",MarkerSize=4);
                case 5 % plotMap(obj,displayAOI,ptsToDisplay,SINR,BSLatLon)
                    pltsToDisplay = varargin{1};
                    sinr = varargin{2};
                    bsPosition = varargin{3};
                    dataScatterPlot(pltsToDisplay,sinr);
                    hold on;
                    % plot BS
                    hbs = geoscatter(bsPosition(:,1),bsPosition(:,2),16^2,"red","filled","pentagram");
                    legend(hbs,'Base station')
                case 6 % plotMap(obj,displayAOI,ptsToDisplay,SINR,BSLatLon,interfBSLatLon)
                    pltsToDisplay = varargin{1};
                    sinr = varargin{2};
                    bsPosition = varargin{3};        
                    interfBSPosition = varargin{4};
                    dataScatterPlot(pltsToDisplay,sinr);
                    % plot BS and interfering BS
                    hbs = geoscatter(bsPosition(:,1),bsPosition(:,2),16^2,"red","filled","pentagram");
                    hinterf = geoscatter(interfBSPosition(:,1),interfBSPosition(:,2),16^2,"magenta","filled","pentagram");
                    legend([hbs hinterf],["Base station" "Interfering base station"],"Location","north")
            end
        end

    end
end

function [s,c] = dataScatterPlot(ptsToDisplay,data)
    varNames = {'Lat' 'Lon' 'SINR'};
    tbl = table(ptsToDisplay(:,1),ptsToDisplay(:,2),data,'VariableNames',varNames);
    s = geoscatter(tbl,"Lat","Lon","filled"); % plot UEs
    s.SizeData = 80;            % UE marker size
    s.ColorVariable = "SINR";   % the SINR table column is color coded    
    c = colorbar;               % enable the color bar   
    if min(data) == max(data)
        s.Parent.CLim = [min(data) max(data)+10*eps];  % set range for color bar
        c.TickLabels = compose('%.2f',c.Ticks);        % 2 decimal points 
    else
        s.Parent.CLim = [min(data) max(data)];  % set range for color bar
    end
    c.Label.String = "SINR";    % color bar label
    hold on;
end
