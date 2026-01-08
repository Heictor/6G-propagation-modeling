# 6G Urban SINR & Ray Tracing Simulator

## 1. Overview
This project is a high-fidelity MATLAB simulation designed to model **6G wireless propagation (14 GHz)** in dense urban environments (Tokyo). It leverages real-world **OpenStreetMap (OSM)** data to construct a geometrically accurate simulation, applies **Ray Tracing** physics to model signal propagation, and calculates the **Signal-to-Interference-plus-Noise Ratio (SINR)** for User Equipments (UEs) distributed in street canyons.

The core innovation of this tool is its ability to **enrich raw geometric data** with heuristic physical properties and perform **intelligent filtering** to remove map artifacts, ensuring realistic coverage analysis.

## 2. Key Features & Innovations

### A. Intelligent Geodata Processing
* **Dynamic Material Heuristics:** The system infers building materials ("Glass" vs. "Concrete" vs. "Wood") based on OSM tags (e.g., `amenity:shrine` $\to$ Wood, `building:apartments` $\to$ Concrete) and applies height-based rules (e.g., Buildings > 40m $\to$ Glass).
* **Ghost Zone Filtering:** Implements a robust filter in `RegionOfInterest.m` and `process_osm_buildings.m` to strip out "Land Use" polygons (e.g., residential zones) that visually obscure streets and block UE generation.
* **Height Inference:** Automatically estimates heights using floor counts (`building:levels * 3m`) when explicit data is missing.

### B. High-Fidelity Physics
* **Frequency:** 14 GHz (Mid-band 6G spectrum).
* **Ray Tracing:** Utilizes the Shooting and Bouncing Rays (SBR) method with up to **3 reflections** and **1 diffraction** to model Non-Line-of-Sight (NLOS) propagation.
* **Interference Modeling:** Simulates interfering gNBs to create realistic noise floor conditions.

### C. Automated Reporting
* **Smart Visualization:** Generates Material and Height maps with **auto-padded camera limits** (+10% margin) to ensure no buildings are cropped at the edges.
* **Structured Output:** Automatically creates directory trees (`Results/Figures` and `Results/Data`) to organize simulation artifacts.

---

## 3. Simulation Results

### A. Building Material Map
*Visualizes the inferred materials. High-rise buildings are classified as Glass (Cyan), temples as Wood (Brown), and general infrastructure as Concrete (Blue).*

![Material Map](Results/Figures/Tokyo_2000UEs_MaterialMap.png)

### B. Building Height Map
*Visualizes verticality in the Region of Interest. Used to verify the "Urban Canyon" depth for Ray Tracing.*

![Height Map](Results/Figures/Tokyo_2000UEs_HeightMap.png)

### C. 6G SINR Coverage Map
*The final output showing the Signal-to-Interference-plus-Noise Ratio for 5,000 UEs. Red stars indicate the gNB location.*

![SINR Map](Results/Figures/Tokyo_2000UEs_SINRMap.png)

---

## 4. Project Structure

| File | Description |
| :--- | :--- |
| **`SINR6G.m`** | **Main Controller.** Orchestrates the simulation, sets physics parameters (14 GHz, 40 dBm), runs the ray tracer, and manages the results pipeline. |
| **`process_osm_buildings.m`** | **Data Engine.** Parses the raw OSM table. Responsible for the dictionary lookups, material heuristics, and cleaning the geometry table. |
| **`RegionOfInterest.m`** | **Map Class.** Handles the loading of the `.osm` file, manages the coordinate system, and executes the **Random UE Drop** logic (ensuring UEs fall outdoors). |

---

## 5. System Requirements
* **MATLAB R2023b** or newer.
* **Required Toolboxes:**
    * 5G Toolbox
    * Phased Array System Toolbox
    * Mapping Toolbox
    * Communications Toolbox
    * Antenna Toolbox

## 6. How to Run
1.  Place the `Tokyo.osm` file in the `.\Resources\OpenStreetMaps\` directory.
2.  Open `SINR6G.m`.
3.  Adjust `numberUEs` in Section 2 if needed (Default: 2000).
4.  Run the script.
5.  Check the `Results/` folder for generated figures and data.
