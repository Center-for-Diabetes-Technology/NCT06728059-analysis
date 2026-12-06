function keep = hotel_analysis_population(P)
%HOTEL_ANALYSIS_POPULATION  Participants included in the supervised-phase analysis.
%   BPRL did not activate during the first supervised night of admission 1
%   (software malfunction), so participants of admission 1 randomized to BPRL
%   first are excluded from the supervised-phase comparison.
keep = ~(P.admission == 1 & P.sequence == "BPRL_BPS");
end
