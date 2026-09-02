close all; clear; clc;

dataRoot = fullfile("Results","Data");
outputRoot = fullfile("Results","DatasetAudit");

audit = auditDynaSlicerPowerDataset(dataRoot,outputRoot);

disp(audit.report);
if any(~audit.report.Pass)
    warning("One or more scenarios failed validation. Review Dataset_Validation_Issues.csv.");
else
    fprintf("All nine baseline scenarios passed the audit.\n");
end