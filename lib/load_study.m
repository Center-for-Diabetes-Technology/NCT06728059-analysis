function S = load_study(dataDir)
%LOAD_STUDY  Read the study inputs and cut each record into the analysis periods.
%
%   S = LOAD_STUDY(dataDir) returns
%     S.participants   table, one row per participant (adds hba1c_mmol)
%     S.record         DIAX array, full record after exclusions
%     S.week1          DIAX array, at-home week 1 (AIDANET + BPS)
%     S.week2          DIAX array, at-home week 2 (AIDANET + BPRL)
%     S.hotelBPS       DIAX array, supervised admission with BPS
%     S.hotelBPRL      DIAX array, supervised admission with BPRL
%     S.window         table of period start/end times, one row per participant
%   All arrays are aligned with the rows of S.participants.
%
%   Data recorded from 4 h before to 2 h after each non-routine infusion-set
%   change are removed from every period, so that hyperglycemia caused by
%   site failure is not attributed to the algorithm.

P = readtable(fullfile(dataDir, 'participants.csv'), 'TextType', 'string');
P.hba1c_mmol = 10.929 * (P.hba1c_percent - 2.15);   % % -> mmol/mol (IFCC)

A = read_with_times(fullfile(dataDir, 'admissions.csv'));
X = read_with_times(fullfile(dataDir, 'infusion_set_changes.csv'));

n = height(P);
[record, week1, week2, hotelBPS, hotelBPRL] = deal(cell(1, n));
W = table('Size', [n, 8], ...
    'VariableTypes', repmat({'datetime'}, 1, 8), ...
    'VariableNames', {'week1_start', 'week1_end', 'week2_start', 'week2_end', ...
    'hotelBPS_start', 'hotelBPS_end', 'hotelBPRL_start', 'hotelBPRL_end'});

for k = 1:n
    rec = DIAX(fullfile(dataDir, 'diax', sprintf('%d.json', P.id(k))));

    x = X(X.id == P.id(k) & X.routine == 0, :);
    for j = 1:height(x)
        rec.removeBetween(x.datetime(j) - hours(4), x.datetime(j) + hours(2));
    end

    a = A(A.admission == P.admission(k), :);
    if height(a) ~= 1
        error('Participant %d: admission %d not found in admissions.csv.', P.id(k), P.admission(k));
    end
    switch P.sequence(k)
        case "BPS_BPRL"
            bps = [a.hotel1_start, a.hotel1_end];
            bprl = [a.hotel2_start, a.hotel2_end];
        case "BPRL_BPS"
            bprl = [a.hotel1_start, a.hotel1_end];
            bps = [a.hotel2_start, a.hotel2_end];
        otherwise
            error('Participant %d: unknown sequence "%s".', P.id(k), P.sequence(k));
    end
    W(k, :) = {a.home1_start, a.home1_end, a.hotel2_end, a.home2_end, bps(1), bps(2), bprl(1), bprl(2)};

    record{k} = rec;
    week1{k} = cut(rec, W.week1_start(k), W.week1_end(k));
    week2{k} = cut(rec, W.week2_start(k), W.week2_end(k));
    hotelBPS{k} = cut(rec, W.hotelBPS_start(k), W.hotelBPS_end(k));
    hotelBPRL{k} = cut(rec, W.hotelBPRL_start(k), W.hotelBPRL_end(k));
end

S.participants = P;
S.record = [record{:}];
S.week1 = [week1{:}];
S.week2 = [week2{:}];
S.hotelBPS = [hotelBPS{:}];
S.hotelBPRL = [hotelBPRL{:}];
S.window = W;
end

function out = cut(rec, t0, t1)
% Copy of rec restricted to [t0, t1] (DIAX trims every stream on assignment).
out = rec.copy();
out.startDate = t0;
out.endDate = t1;
end

function T = read_with_times(file)
% readtable with every column except id/admission/routine parsed as local time.
opts = detectImportOptions(file, 'TextType', 'string');
tcols = setdiff(opts.VariableNames, {'id', 'admission', 'routine'}, 'stable');
opts = setvartype(opts, tcols, 'datetime');
opts = setvaropts(opts, tcols, 'InputFormat', 'yyyy-MM-dd HH:mm');
T = readtable(file, opts);
end
