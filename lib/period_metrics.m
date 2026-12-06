function m = period_metrics(subj, kind, window)
%PERIOD_METRICS  Glycemic and insulin outcomes of one participant-period.
%
%   m = PERIOD_METRICS(subj, kind, window)
%     subj    DIAX object restricted to the period
%     kind    'daily'      at home: metrics are computed for each noon-to-noon
%                          day and averaged over evaluable days (>70% of the
%                          day with CGM); the week is evaluable with at least
%                          70% of its 6 days.
%             'admission'  supervised admission: metrics over the whole
%                          admission, evaluable with more than 16 h of CGM.
%     window  'overall' | 'day' (06:00-24:00) | 'night' (00:00-06:00)
%
%   Glucose thresholds are in mg/dL: 54 (3.0), 70 (3.9), 140 (7.8),
%   180 (10.0), 250 (13.9 mmol/L). Insulin outcomes are per day ('daily') or
%   per admission ('admission'). m.evaluable_n is the number of evaluable
%   days ('daily') or the hours of CGM ('admission').

% DIAX daily intervals are [from, to) in minutes of the day, wrapping at midnight
switch window
    case 'overall', interval = [];
    case 'day',     interval = [6, 0] * 60;
    case 'night',   interval = [0, 6] * 60;
    otherwise, error('Unknown window "%s".', window);
end

switch kind
    case 'daily'
        days_ = subj.getDays(-12/24);  % day k runs from noon of day k-1 to noon of day k
        if iscell(days_), days_ = [days_{:}]; end
        days_ = days_([days_.durationCGM] > days(0.7));
        m.evaluable_n = numel(days_);
        evaluable = m.evaluable_n >= 0.7 * 6;
    case 'admission'
        days_ = subj;
        m.evaluable_n = hours(subj.durationCGM);
        evaluable = m.evaluable_n > 16;
    otherwise
        error('Unknown kind "%s".', kind);
end

names = {'TIR', 'TTIR', 'TAR2', 'TAR1', 'TBR1', 'TBR2', 'CV', ...
    'TotalInsulin', 'AutoBolusInsulin', 'NumAutoBolus'};
if ~evaluable
    for f = names
        m.(f{1}) = NaN;
    end
    return;
end

m.TIR  = mean(time_in(days_, 70, 180.5, interval));
m.TTIR = mean(time_in(days_, 70, 140.5, interval));
m.TAR2 = mean(time_in(days_, 250, Inf, interval));
m.TAR1 = mean(time_in(days_, 180.5, Inf, interval));
m.TBR1 = mean(time_in(days_, 0, 70, interval));
m.TBR2 = mean(time_in(days_, 0, 54, interval));
m.CV   = mean(days_.getGlucoseCV(interval));
m.TotalInsulin     = mean(days_.getTotalBolus(interval) + basal_total(days_, interval));
m.AutoBolusInsulin = mean(days_.getTotalCarbBolus(interval));
m.NumAutoBolus     = mean(days_.getNumberOfCarbBolus(0, interval));
end

function v = basal_total(subjs, interval)
% Basal insulin (U) of each record, as DIAX getTotalBasal. DIAX returns a
% duration when an interval is given (it pads with hours(0), DIAX.m), so the
% interval case is computed here with the same rule: each rate sample counts
% until the next one and is assigned to the time of day it starts.
if isempty(interval)
    v = subjs.getTotalBasal();
    return;
end
v = zeros(1, numel(subjs));
for k = 1:numel(subjs)
    tt = subjs(k).basalRate;
    if isempty(tt) || height(tt) < 2
        continue;
    end
    units = [hours(diff(tt.Time)); 0] .* tt.Value;
    tod = minutes(timeofday(tt.Time));
    if interval(2) > interval(1)
        mask = tod >= interval(1) & tod < interval(2);
    else
        mask = tod >= interval(1) | tod < interval(2);
    end
    v(k) = sum(units(mask));
end
end

function v = time_in(subjs, lo, hi, interval)
% % time with CGM in [lo, hi) mg/dL for each record, as DIAX getTimeIn. With no
% interval DIAX resamples CGM to 5 min and counts the empty bins as out of
% range, so that case is computed here on the same grid without empty bins.
if ~isempty(interval)
    v = subjs.getTimeIn(lo, hi, interval);
    return;
end
v = nan(1, numel(subjs));
for k = 1:numel(subjs)
    if isempty(subjs(k).cgm), continue; end
    g = retime(subjs(k).cgm, 'regular', 'mean', 'TimeStep', minutes(5));
    g = g.Value(~isnan(g.Value));
    v(k) = 100 * mean(g >= lo & g < hi);
end
end
