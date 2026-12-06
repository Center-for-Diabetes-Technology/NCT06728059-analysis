function [thermo, insulin] = figure_summary(T, arms)
%FIGURE_SUMMARY  Thermometer and insulin-bar values, from a PERIOD_TABLE.
%   [thermo, insulin] = FIGURE_SUMMARY(T, arms), arms e.g. {'BPRL', 'BPS'}
%     thermo   5 x arms, mean % time >13.9, 10.0-13.9, 3.9-10.0, 3.0-3.9,
%              <3.0 mmol/L (participant means, as in the outcome tables)
%     insulin  2 x arms, mean [basal + correction; automated bolus] (U), i.e.
%              [TotalInsulin - AutoBolusInsulin; AutoBolusInsulin]
thermo = zeros(5, numel(arms));
insulin = zeros(2, numel(arms));
for a = 1:numel(arms)
    d = T(T.Treatment == arms{a}, :);
    thermo(:, a) = mean([d.TAR2, d.TAR1 - d.TAR2, d.TIR, d.TBR1 - d.TBR2, d.TBR2], 1, 'omitnan')';
    insulin(:, a) = mean([d.TotalInsulin - d.AutoBolusInsulin, d.AutoBolusInsulin], 1, 'omitnan')';
end
insulin = round(insulin, 1);
end
