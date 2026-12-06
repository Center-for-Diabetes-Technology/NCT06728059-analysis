function cfg = study_config()
%STUDY_CONFIG  Paths used by every analysis script, and MATLAB path setup.
%
%   By default the scripts run on the synthetic example in data_example/.
%   To run on the trial data, point NCT06728059_DATA at the folder written by
%   prepare/convert_to_diax.py, e.g.
%       setenv('NCT06728059_DATA', 'C:\path\to\private\DIAX')
%   DIAX is expected next to this repository (../DIAX); override with
%       setenv('DIAX_MATLAB', 'C:\path\to\DIAX\utils\matlab')

root = fileparts(mfilename('fullpath'));

cfg.dataDir = env_or_default('NCT06728059_DATA', fullfile(root, 'data_example'));
cfg.diaxDir = env_or_default('DIAX_MATLAB', fullfile(root, '..', 'DIAX', 'utils', 'matlab'));
[~, dataName] = fileparts(cfg.dataDir);
cfg.resultsDir = fullfile(root, 'results', dataName);

addpath(cfg.diaxDir);
addpath(fullfile(root, 'lib'));
if exist('DIAX', 'class') ~= 8
    error(['DIAX class not found in %s. Clone https://github.com/Center-for-Diabetes-Technology/DIAX ' ...
        'next to this repository or set DIAX_MATLAB.'], cfg.diaxDir);
end
if ~isfile(fullfile(cfg.dataDir, 'participants.csv'))
    error('No participants.csv in %s.', cfg.dataDir);
end
if ~isfolder(cfg.resultsDir)
    mkdir(cfg.resultsDir);
end
end

function v = env_or_default(name, default)
v = getenv(name);
if isempty(v)
    v = default;
end
end
