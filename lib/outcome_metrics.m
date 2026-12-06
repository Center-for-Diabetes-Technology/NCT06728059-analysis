function M = outcome_metrics()
%OUTCOME_METRICS  Outcomes reported in the outcome tables: {variable, label}.
M = {
    'TIR',              'Time in range (3.9-10.0 mmol/L), %'
    'TTIR',             'Time in tight range (3.9-7.8 mmol/L), %'
    'TAR2',             'Time above range >13.9 mmol/L, %'
    'TAR1',             'Time above range >10.0 mmol/L, %'
    'TBR1',             'Time below range <3.9 mmol/L, %'
    'TBR2',             'Time below range <3.0 mmol/L, %'
    'CV',               'Coefficient of variation, %'
    'TotalInsulin',     'Total insulin (Units)'
    'AutoBolusInsulin', 'Automated bolus insulin (Units)'
    'NumAutoBolus',     'Number of automated boluses'
    };
end
