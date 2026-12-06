%% NCT06728059 - baseline characteristics (Table 1)
% Continuous variables: mean (SD) [min ; max]. Categorical: n (%).
% Writes results/<dataset>/table1_demographics.csv

clear;
cfg = study_config();
P = readtable(fullfile(cfg.dataDir, 'participants.csv'), 'TextType', 'string');
P.hba1c_mmol = 10.929 * (P.hba1c_percent - 2.15);   % % -> mmol/mol (IFCC)

groups = {
    'All participants',                      true(height(P), 1)
    'Randomized BPRL first',                 P.sequence == "BPRL_BPS"
    'Randomized BPS first',                  P.sequence == "BPS_BPRL"
    'Supervised-phase analysis population',  hotel_analysis_population(P)
    };
continuous = {
    'age',           'Age (years)'
    't1d_duration',  'Duration of diabetes (years)'
    'bmi',           'BMI (kg/m^2)'
    'hba1c_mmol',    'Screening glycated haemoglobin (mmol/mol)'
    'hba1c_percent', 'Screening glycated haemoglobin (%)'
    'tdi_7day',      'Screening 7-day average total daily insulin (Units)'
    };
categorical_ = {'gender', 'Gender'; 'race', 'Race'; 'ethnicity', 'Ethnicity'};

rows = {};
for v = 1:size(continuous, 1)
    x = P.(continuous{v, 1});
    rows(end + 1, :) = [continuous(v, 2), cellfun(@(g) sprintf('%.1f (%.1f) [%.1f ; %.1f]', ...
        mean(x(g), 'omitnan'), std(x(g), 'omitnan'), min(x(g)), max(x(g))), groups(:, 2)', ...
        'UniformOutput', false)]; %#ok<SAGROW>
end
for v = 1:size(categorical_, 1)
    x = P.(categorical_{v, 1});
    levels = unique(x(x ~= "" & ~ismissing(x)));
    if strcmp(categorical_{v, 1}, 'gender')
        levels = intersect(["Female", "Male", "Other", "Prefer not to answer"], levels, 'stable');
    end
    for l = levels'
        rows(end + 1, :) = [{sprintf('%s - %s', categorical_{v, 2}, l)}, cellfun(@(g) sprintf('%d (%.1f%%)', ...
            sum(x(g) == l), 100 * sum(x(g) == l) / max(sum(g), 1)), groups(:, 2)', ...
            'UniformOutput', false)]; %#ok<SAGROW>
    end
end

headers = [{'Characteristic'}, cellfun(@(name, g) sprintf('%s (N=%d)', name, sum(g)), ...
    groups(:, 1)', groups(:, 2)', 'UniformOutput', false)];
T1 = cell2table(rows, 'VariableNames', headers);
writetable(T1, fullfile(cfg.resultsDir, 'table1_demographics.csv'));
disp(T1);
