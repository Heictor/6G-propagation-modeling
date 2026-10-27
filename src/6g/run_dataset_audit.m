close all; clear; clc;

dataRoot = fullfile(sixgRepositoryPath('results'),"DataEnriched");
outputRoot = fullfile(sixgRepositoryPath('results'),"DatasetAuditEnriched");

audit = auditDynaSlicerPowerDataset(dataRoot,outputRoot);

disp(audit.report);
if any(~audit.report.Pass)
    warning("One or more scenarios failed validation. Review Dataset_Validation_Issues.csv.");
else
    fprintf("All nine baseline scenarios passed the audit.\n");
end