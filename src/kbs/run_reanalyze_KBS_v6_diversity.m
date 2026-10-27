close all; clear; clc;
addpath(fileparts(mfilename('fullpath')),'-begin');
resultRoot=kbsRepositoryPath('results','KBS_Benchmark_05dB_Parallel_v6');
caseRoot=kbsRepositoryPath('cases');
outputRoot=kbsRepositoryPath('results','KBS_Stage1_v7','Diversity_Reanalysis');
report=reanalyze_KBS_v6_diversity(resultRoot,caseRoot,outputRoot); %#ok<NASGU>
