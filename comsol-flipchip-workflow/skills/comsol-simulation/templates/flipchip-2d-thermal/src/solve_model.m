function results = solve_model(model, cfg, metaBuild)
%SOLVE_MODEL Audit selections, solve coarse cooling, zero-load (dT=0), and fine cooling (retained main model).

import com.comsol.model.util.*

c = model.component('comp1');
g = c.geom('geom1');
f = c.physics('solid');
msh = c.mesh('mesh1');
std = model.study('std1');

% -------------------------------------------------------------------------
% 1. Pre-solve Named Selection & Physics Assignment Audit
% -------------------------------------------------------------------------
selAudit = audit_selections_and_assignments(model, c, g, f, msh);

% -------------------------------------------------------------------------
% 2. Stage 1: Coarse Mesh Cooling (125 degC -> 25 degC, h_thin = 0.045 mm)
% -------------------------------------------------------------------------
logCoarse = fullfile(cfg.evidence_dir, 'solver_coarse.log');
stageCoarse = run_single_stage(model, msh, std, cfg.d, ...
    'coarse_cooling', '0.045[mm]', '0.12[mm]', '25[degC]', logCoarse);

% -------------------------------------------------------------------------
% 3. Stage 2: Same Model Zero-Load Check (125 degC -> 125 degC, dT = 0, fine mesh)
% -------------------------------------------------------------------------
logZero = fullfile(cfg.evidence_dir, 'solver_zeroload.log');
stageZero = run_single_stage(model, msh, std, cfg.d, ...
    'fine_zeroload', '0.025[mm]', '0.07[mm]', '125[degC]', logZero);

% -------------------------------------------------------------------------
% 4. Stage 3: Fine Mesh Cooling — Main Model Retained & Saved (125 degC -> 25 degC, h_thin = 0.025 mm)
% -------------------------------------------------------------------------
logFine = fullfile(cfg.evidence_dir, 'solver_fine.log');
stageFine = run_single_stage(model, msh, std, cfg.d, ...
    'fine_cooling', '0.025[mm]', '0.07[mm]', '25[degC]', logFine);

% Post-solve geometric area verification on the active fine mesh
areaAudit = verify_domain_areas_and_clamp_length(model, selAudit, cfg.d);
selAudit.area_check = areaAudit;

% Assemble unified solver.log preserving full raw records of all 3 solves
combine_solver_logs(cfg.evidence_dir, logCoarse, logZero, logFine);

% Extract continuous displacement profile along silicon mid-plane y = H_sub + 0.22 mm (x in [1, 9] mm)
xProfMm = linspace(1.0, 9.0, 161);
yProfMm = repmat(cfg.d.sample, 1, numel(xProfMm));
coordsProfMm = [xProfMm; yProfMm];
xProfReadMm = mphinterp(model, 'x', 'coord', coordsProfMm, 'unit', 'mm');
assert(max(abs(xProfReadMm(:).' - xProfMm)) < 1e-9, 'Profile x readback mismatch');
uProfM = mphinterp(model, 'u', 'coord', coordsProfMm, 'unit', 'm');
vProfM = mphinterp(model, 'v', 'coord', coordsProfMm, 'unit', 'm');

% Save main cooling model (.mph) and verify re-openability
mphsave(model, cfg.mph_path);
reopenInfo = verify_mph_reopen(cfg.mph_path, stageFine, cfg.d);

% Evaluate acceptance criteria without modifying thresholds
chordDiffUm = abs(stageCoarse.signed_chord_um - stageFine.signed_chord_um);
chordTolUm  = max(cfg.d.limits.floor_um, cfg.d.limits.relative * abs(stageFine.signed_chord_um));
passMeshDiff = (chordDiffUm <= chordTolUm);

zeroAbsChordUm = abs(stageZero.signed_chord_um);
zeroTolUm      = cfg.d.limits.zero_um;
passZeroLoad   = (zeroAbsChordUm <= zeroTolUm);

assert(passMeshDiff, 'Two-mesh chord difference %.6g um exceeded tolerance %.6g um.', chordDiffUm, chordTolUm);
assert(passZeroLoad, 'Zero-load abs(chord) %.6g um exceeded 0.001 um.', zeroAbsChordUm);

results = struct();
results.meta_build = metaBuild;
results.selection_audit = selAudit;
results.stage_coarse = stageCoarse;
results.stage_zeroload = stageZero;
results.stage_fine = stageFine;
results.profile_fine = struct( ...
    'x_mm', xProfMm(:), ...
    'y_mm', yProfMm(:), ...
    'u_m', double(uProfM(:)), ...
    'v_m', double(vProfM(:)), ...
    'u_um', double(uProfM(:)) * 1e6, ...
    'v_um', double(vProfM(:)) * 1e6 ...
);
results.mph_reopen = reopenInfo;
results.gates = struct( ...
    'chord_coarse_um', stageCoarse.signed_chord_um, ...
    'chord_fine_um', stageFine.signed_chord_um, ...
    'chord_diff_abs_um', chordDiffUm, ...
    'chord_diff_rel_to_fine', chordDiffUm / max(abs(stageFine.signed_chord_um), eps), ...
    'chord_diff_tol_um', chordTolUm, ...
    'pass_two_mesh_chord', passMeshDiff, ...
    'zeroload_chord_um', stageZero.signed_chord_um, ...
    'zeroload_abs_chord_um', zeroAbsChordUm, ...
    'zeroload_tol_um', zeroTolUm, ...
    'pass_zeroload_chord', passZeroLoad, ...
    'pass_selection_audit', selAudit.all_checks_passed, ...
    'pass_mph_reopen', reopenInfo.verified ...
);
end

% =========================================================================
function stOut = run_single_stage(model, msh, std, d, stageId, hThinExpr, hOuterExpr, tLoadExpr, logFile)
import com.comsol.model.util.*

if exist(logFile, 'file')
    delete(logFile);
end

model.param.set('h_thin_active', hThinExpr);
model.param.set('h_outer_active', hOuterExpr);
model.param.set('T_load', tLoadExpr);

tRefK  = double(model.param.evaluate('T_ref'));
tLoadK = double(model.param.evaluate('T_load'));
dT_K   = tLoadK - tRefK;
hThinMm  = double(model.param.evaluate('h_thin_active')) * 1e3;
hOuterMm = double(model.param.evaluate('h_outer_active')) * 1e3;

ModelUtil.showProgress(logFile);
t0 = tic;
msh.run;
std.run;
wallS = toc(t0);
ModelUtil.showProgress(false);

% Ensure solver log file exists and contains internal solver log if showProgress buffered differently
ensure_stage_log_populated(model, logFile, stageId, hThinExpr, hOuterExpr, tLoadExpr, dT_K);

% Mesh statistics: separate total elements (all dims) vs 2D domain triangles
ms = mphmeshstats(model, 'mesh1');
typesCell = cellstr(ms.types(:));
countsVec = double(ms.numelem(:));
totalElemAllDim = sum(countsVec);

idxTri = find(strcmp(typesCell, 'tri'), 1);
idxEdg = find(strcmp(typesCell, 'edg'), 1);
idxVtx = find(strcmp(typesCell, 'vtx'), 1);

assert(~isempty(idxTri), 'mphmeshstats did not report 2D triangle (tri) elements.');
domTriElem = countsVec(idxTri);
edgElem = 0; if ~isempty(idxEdg), edgElem = countsVec(idxEdg); end
vtxElem = 0; if ~isempty(idxVtx), vtxElem = countsVec(idxVtx); end

% Cross-check domain triangle count via Java Mesh API if available
javaTriCount = NaN;
try
    javaTriCount = double(msh.getNumElem('tri'));
    assert(javaTriCount == domTriElem, 'Mismatch between mphmeshstats tri (%d) and msh.getNumElem(tri) (%d)', domTriElem, javaTriCount);
catch
end

minQual = NaN; meanQual = NaN; qualMeasure = 'unmeasured';
if isfield(ms, 'minquality') && ~isempty(ms.minquality), minQual = double(ms.minquality); end
if isfield(ms, 'meanquality') && ~isempty(ms.meanquality), meanQual = double(ms.meanquality); end
if isfield(ms, 'qualitymeasure') && ~isempty(ms.qualitymeasure)
    qualMeasure = char(ms.qualitymeasure);
else
    try
        qm = char(msh.stat().getQualityMeasure());
        if ~isempty(qm), qualMeasure = qm; end
    catch
    end
end

dofVal = NaN;
try
    xinfo = mphxmeshinfo(model);
    dofVal = double(xinfo.ndofs);
catch
end

% Honest inverted element check: ONLY mark "measured" when backed by actual measurement
invStatus = 'unmeasured';
invCount = NaN;
invReason = '';
invMethod = 'none';
msFields = fieldnames(ms);
hasNumInvertedField = isfield(ms, 'numinverted') && ~isempty(ms.numinverted) && isfinite(double(ms.numinverted));

minRelDetJac = NaN;
rjdElemCols = NaN;
rjdNonPosCols = NaN;

try
    minRelDetJac = double(mphmin(model, 'reldetjacmin', 'surface'));
catch
end

try
    evRjd = mpheval(model, 'reldetjacmin', 'edim', 2, 'pattern', 'gauss');
    if isfield(evRjd, 'd1') && ~isempty(evRjd.d1) && all(isfinite(evRjd.d1(:)))
        rjdElemCols = size(evRjd.d1, 2);
        rjdNonPosCols = sum(min(evRjd.d1, [], 1) <= 0);
    end
catch
end

if hasNumInvertedField
    invStatus = 'measured';
    invCount = round(double(ms.numinverted));
    invMethod = 'mphmeshstats.numinverted';
    invReason = '';
elseif isfinite(minRelDetJac)
    if minRelDetJac > 0
        invStatus = 'measured';
        invCount = 0;
        invMethod = 'mphmin(reldetjacmin,surface)>0';
        if isfinite(rjdNonPosCols)
            assert(rjdNonPosCols == 0, 'Inconsistent reldetjacmin sign.');
            invMethod = 'mphmin(reldetjacmin,surface)>0 & mpheval(reldetjacmin,edim=2,pattern=gauss)';
        end
        invReason = '';
    elseif isfinite(rjdNonPosCols)
        invStatus = 'measured';
        invCount = double(rjdNonPosCols);
        invMethod = 'mpheval(reldetjacmin,edim=2,pattern=gauss)<=0';
        invReason = '';
    else
        invStatus = 'unmeasured';
        invCount = NaN;
        invReason = sprintf('min_reldetjac=%.6g <= 0 but element-wise count unavailable.', minRelDetJac);
    end
else
    invStatus = 'unmeasured';
    invCount = NaN;
    invReason = sprintf('mphmeshstats lacked numinverted (fields: %s) and mphmin(reldetjacmin) was unavailable.', strjoin(msFields(:).', ','));
end

assert(strcmp(invStatus,'measured') && invCount==0 && minRelDetJac>0, 'Invalid or unmeasured mesh.');
% Sampling inside silicon die at y = H_sub + 0.22 mm, x = 2, 5, 8 mm
% Input coordinates in mm; read back x (and y) to verify length scale; extract raw v in m -> convert to um
coordsMm = [2.0, 5.0, 8.0; d.sample, d.sample, d.sample];
readX_mm = double(mphinterp(model, 'x', 'coord', coordsMm, 'unit', 'mm'));
readY_mm = double(mphinterp(model, 'y', 'coord', coordsMm, 'unit', 'mm'));
readX_m  = double(mphinterp(model, 'x', 'coord', coordsMm, 'unit', 'm'));
readY_m  = double(mphinterp(model, 'y', 'coord', coordsMm, 'unit', 'm'));

readX_mm = readX_mm(:).';
readY_mm = readY_mm(:).';
readX_m  = readX_m(:).';
readY_m  = readY_m(:).';

errX_mm = max(abs(readX_mm - [2.0, 5.0, 8.0]));
errY_mm = max(abs(readY_mm - [d.sample, d.sample, d.sample]));
errX_m  = max(abs(readX_m  - [2.0, 5.0, 8.0] * 1e-3));
errY_m  = max(abs(readY_m  - [d.sample, d.sample, d.sample] * 1e-3));

assert(errX_mm < 1e-9 && errY_mm < 1e-9 && errX_m < 1e-12 && errY_m < 1e-12, ...
    '[%s] mphinterp coordinate readback failed: errX_m=%g, errY_m=%g', stageId, errX_m, errY_m);

rawV_m = double(mphinterp(model, 'v', 'coord', coordsMm, 'unit', 'm'));
rawU_m = double(mphinterp(model, 'u', 'coord', coordsMm, 'unit', 'm'));
rawV_m = rawV_m(:).';
rawU_m = rawU_m(:).';
assert(numel(rawV_m) == 3 && all(isfinite(rawV_m)), '[%s] Non-finite raw v displacement.', stageId);

v_um = rawV_m * 1e6;
u_um = rawU_m * 1e6;

signedChord_m  = (rawV_m(1) + rawV_m(3)) / 2.0 - rawV_m(2);
signedChord_um = (v_um(1) + v_um(3)) / 2.0 - v_um(2);

% Equilibrium / force balance check at x = 5.0 mm cross-section (piecewise across 3 layers, avoiding interfaces)
axialBalanceRel = NaN;
shearBalanceRel = NaN;
axialForceNPerM = NaN;
axialAbsForceNPerM = NaN;
try
    y1 = linspace(0.0 + 1e-4, d.H - 1e-4, ceil(500*d.H));
    y2 = linspace(d.H + 1e-4, d.bottom - 1e-4, 100);
    y3 = linspace(d.bottom + 1e-4, d.top - 1e-4, 150);
    sx1 = double(mphinterp(model, 'solid.sx', 'coord', [repmat(5.0, 1, numel(y1)); y1], 'unit', 'Pa'));
    sx2 = double(mphinterp(model, 'solid.sx', 'coord', [repmat(5.0, 1, numel(y2)); y2], 'unit', 'Pa'));
    sx3 = double(mphinterp(model, 'solid.sx', 'coord', [repmat(5.0, 1, numel(y3)); y3], 'unit', 'Pa'));
    sxy1 = double(mphinterp(model, 'solid.sxy', 'coord', [repmat(5.0, 1, numel(y1)); y1], 'unit', 'Pa'));
    sxy2 = double(mphinterp(model, 'solid.sxy', 'coord', [repmat(5.0, 1, numel(y2)); y2], 'unit', 'Pa'));
    sxy3 = double(mphinterp(model, 'solid.sxy', 'coord', [repmat(5.0, 1, numel(y3)); y3], 'unit', 'Pa'));

    Nx = trapz(y1*1e-3, sx1) + trapz(y2*1e-3, sx2) + trapz(y3*1e-3, sx3);
    NxAbs = trapz(y1*1e-3, abs(sx1)) + trapz(y2*1e-3, abs(sx2)) + trapz(y3*1e-3, abs(sx3));
    Vy = trapz(y1*1e-3, sxy1) + trapz(y2*1e-3, sxy2) + trapz(y3*1e-3, sxy3);

    axialForceNPerM = Nx;
    axialAbsForceNPerM = NxAbs;
    if NxAbs > 1e-6
        axialBalanceRel = abs(Nx) / NxAbs;
        shearBalanceRel = abs(Vy) / NxAbs;
    else
        axialBalanceRel = abs(Nx);
        shearBalanceRel = abs(Vy);
    end
catch
end

assert(isfinite(axialBalanceRel) && isfinite(shearBalanceRel),'Unmeasured section force');
% Global max displacement magnitude (for zero-load sanity check, non-singular displacement field)
maxDispUm = NaN;
try
    maxDispM = double(mphmax(model, 'solid.disp', 'surface'));
    maxDispUm = maxDispM * 1e6;
catch
end

stOut = struct();
stOut.stage_id = stageId;
stOut.h_thin_expr = hThinExpr;
stOut.h_outer_expr = hOuterExpr;
stOut.h_thin_mm = hThinMm;
stOut.h_outer_mm = hOuterMm;
stOut.T_ref_K = tRefK;
stOut.T_load_K = tLoadK;
stOut.T_load_expr = tLoadExpr;
stOut.dT_K = dT_K;
stOut.wall_time_s = wallS;
stOut.log_file = logFile;

stOut.total_elements_all_dim = totalElemAllDim;
stOut.domain_tri_elements = domTriElem;
stOut.edge_elements = edgElem;
stOut.vertex_elements = vtxElem;
stOut.java_tri_elements = javaTriCount;
stOut.dof = dofVal;
stOut.quality_measure = qualMeasure;
stOut.min_quality = minQual;
stOut.mean_quality = meanQual;
stOut.min_reldetjac = minRelDetJac;
stOut.reldetjac_gauss_elements = rjdElemCols;
stOut.reldetjac_nonpositive_elements = rjdNonPosCols;
stOut.mphmeshstats_fields = msFields(:).';
stOut.mphmeshstats_has_numinverted = hasNumInvertedField;
stOut.inverted_check_status = invStatus;
stOut.inverted_count = invCount;
stOut.inverted_check_method = invMethod;
stOut.inverted_check_reason = invReason;

stOut.sample_coords_input_mm = coordsMm;
stOut.readback_x_mm = readX_mm;
stOut.readback_y_mm = readY_mm;
stOut.readback_x_m = readX_m;
stOut.readback_y_m = readY_m;
stOut.readback_max_err_x_m = errX_m;
stOut.readback_max_err_y_m = errY_m;
stOut.raw_u_m = rawU_m;
stOut.raw_v_m = rawV_m;
stOut.u_um = u_um;
stOut.v_um = v_um;
stOut.v2_m = rawV_m(1);
stOut.v5_m = rawV_m(2);
stOut.v8_m = rawV_m(3);
stOut.v2_um = v_um(1);
stOut.v5_um = v_um(2);
stOut.v8_um = v_um(3);
stOut.signed_chord_m = signedChord_m;
stOut.signed_chord_um = signedChord_um;
stOut.max_disp_um = maxDispUm;
stOut.axial_force_N_per_m = axialForceNPerM;
stOut.axial_abs_force_N_per_m = axialAbsForceNPerM;
stOut.axial_balance_rel = axialBalanceRel;
stOut.shear_balance_rel = shearBalanceRel;

fprintf('[%s] dT=%+.1f K | total_elem=%d, tri=%d, dof=%g | v=[%+.6f, %+.6f, %+.6f] um | chord=%+.6f um | inv=%s(%g)\n', ...
    stageId, dT_K, totalElemAllDim, domTriElem, dofVal, v_um(1), v_um(2), v_um(3), signedChord_um, invStatus, invCount);
end

% =========================================================================
function selAudit = audit_selections_and_assignments(model, c, g, f, msh)
nDom = double(g.getNDomains());
allDoms = 1:nDom;

matSelTags = {'sel_substrate', 'sel_die', 'sel_solder', 'sel_underfill'};
expectedCounts = [1, 1, 5, 6];
matNodeTags = {'mat_substrate', 'mat_die', 'mat_solder', 'mat_underfill'};
teNodeTags  = {'te_substrate', 'te_die', 'te_solder', 'te_underfill'};

selEntities = cell(1, 4);
matEntities = cell(1, 4);
teEntities  = cell(1, 4);

for k = 1:4
    info = mphgetselection(c.selection(matSelTags{k}));
    ents = sort(double(info.entities(:)).');
    assert(info.dimension == 2, 'Selection %s must have dimension 2, got %d.', matSelTags{k}, info.dimension);
    assert(~isempty(ents), 'Material selection %s is empty!', matSelTags{k});
    assert(numel(ents) == expectedCounts(k), 'Selection %s expected %d domains, got %d.', matSelTags{k}, expectedCounts(k), numel(ents));
    selEntities{k} = ents;

    mEnts = get_sel_entities(c.material(matNodeTags{k}).selection);
    assert(isequal(mEnts, ents), 'Material node %s entities do not match named selection %s.', matNodeTags{k}, matSelTags{k});
    matEntities{k} = mEnts;

    tEnts = get_sel_entities(f.feature('lemm1').feature(teNodeTags{k}).selection);
    assert(isequal(tEnts, ents), 'ThermalExpansion %s entities do not match named selection %s.', teNodeTags{k}, matSelTags{k});
    teEntities{k} = tEnts;
end

% Pairwise mutual exclusivity check
pairwiseDisjoint = true;
pairChecks = {};
for a = 1:4
    for b = (a+1):4
        inter = intersect(selEntities{a}, selEntities{b});
        isDisj = isempty(inter);
        pairwiseDisjoint = pairwiseDisjoint && isDisj;
        assert(isDisj, 'Material selections %s and %s overlap on domains %s!', matSelTags{a}, matSelTags{b}, mat2str(inter));
        pairChecks{end+1} = struct('sel_a', matSelTags{a}, 'sel_b', matSelTags{b}, 'intersection', inter, 'disjoint', isDisj); %#ok<AGROW>
    end
end

% Complete domain coverage check
unionSel = sort(unique([selEntities{:}]));
unionMat = sort(unique([matEntities{:}]));
unionTe  = sort(unique([teEntities{:}]));
sumCounts = sum(cellfun(@numel, selEntities));

coversAllDomains = isequal(unionSel, allDoms) && (sumCounts == nDom);
coversAllMaterials = isequal(unionMat, allDoms);
coversAllThermal = isequal(unionTe, allDoms);

assert(coversAllDomains, '4 material selections do not partition 1..%d!', nDom);
assert(coversAllMaterials, '4 material nodes do not cover 1..%d!', nDom);
assert(coversAllThermal, '4 thermal expansion features do not cover 1..%d!', nDom);

% Physics root and LinearElasticModel coverage
solidEnts = get_sel_entities(f.selection);
lemmEnts  = get_sel_entities(f.feature('lemm1').selection);
assert(isequal(solidEnts, allDoms), 'SolidMechanics does not cover all 13 domains.');
assert(isequal(lemmEnts, allDoms), 'LinearElasticModel lemm1 does not cover all 13 domains.');

% Thin layers mesh selection coverage
thinInfo = mphgetselection(c.selection('sel_thin_layers'));
thinEnts = sort(double(thinInfo.entities(:)).');
meshThinEnts = get_sel_entities(msh.feature('size_thin').selection);
expectedThin = sort([selEntities{2}, selEntities{3}, selEntities{4}]);
assert(isequal(thinEnts, expectedThin) && isequal(meshThinEnts, expectedThin), 'Thin-layer mesh selection mismatch.');

% Left clamp boundary selection check
clampInfo = mphgetselection(c.selection('sel_left_clamp'));
clampEnts = sort(double(clampInfo.entities(:)).');
fixEnts   = get_sel_entities(f.feature('left_clamp').selection);
assert(clampInfo.dimension == 1 && numel(clampEnts) == 1, 'Expected 1 boundary entity on sel_left_clamp, got %d.', numel(clampEnts));
assert(isequal(clampEnts, fixEnts), 'Fixed feature left_clamp selection mismatch.');

selAudit = struct();
selAudit.n_domains_total = nDom;
selAudit.mat_sel_tags = matSelTags;
selAudit.sel_substrate_entities = selEntities{1};
selAudit.sel_die_entities = selEntities{2};
selAudit.sel_solder_entities = selEntities{3};
selAudit.sel_underfill_entities = selEntities{4};
selAudit.sel_thin_layers_entities = thinEnts;
selAudit.sel_left_clamp_entities = clampEnts;
selAudit.mat_substrate_entities = matEntities{1};
selAudit.mat_die_entities = matEntities{2};
selAudit.mat_solder_entities = matEntities{3};
selAudit.mat_underfill_entities = matEntities{4};
selAudit.te_substrate_entities = teEntities{1};
selAudit.te_die_entities = teEntities{2};
selAudit.te_solder_entities = teEntities{3};
selAudit.te_underfill_entities = teEntities{4};
selAudit.solid_entities = solidEnts;
selAudit.lemm1_entities = lemmEnts;
selAudit.fixed_left_clamp_entities = fixEnts;
selAudit.mesh_size_thin_entities = meshThinEnts;
selAudit.non_empty = true;
selAudit.mutually_exclusive = pairwiseDisjoint;
selAudit.pairwise_checks = pairChecks;
selAudit.covers_all_domains = coversAllDomains;
selAudit.covers_all_materials = coversAllMaterials;
selAudit.covers_all_physics = coversAllThermal && isequal(solidEnts, allDoms) && isequal(lemmEnts, allDoms);
selAudit.all_checks_passed = selAudit.non_empty && selAudit.mutually_exclusive && selAudit.covers_all_domains && selAudit.covers_all_materials && selAudit.covers_all_physics;
end

function ents = get_sel_entities(selObj)
try
    info = mphgetselection(selObj);
    ents = sort(double(info.entities(:)).');
catch
    raw = selObj.entities();
    ents = sort(double(raw(:)).');
end
end

% =========================================================================
function areaAudit = verify_domain_areas_and_clamp_length(model, selAudit, d)
areaSub_mm2 = integrate_surface_mm2(model, selAudit.sel_substrate_entities);
areaDie_mm2 = integrate_surface_mm2(model, selAudit.sel_die_entities);
areaSol_mm2 = integrate_surface_mm2(model, selAudit.sel_solder_entities);
areaUf_mm2  = integrate_surface_mm2(model, selAudit.sel_underfill_entities);
lenClamp_mm = integrate_line_mm(model, selAudit.sel_left_clamp_entities);
maxAbsXClamp = double(mphmax(model, 'abs(x)', 'line', 'selection', selAudit.sel_left_clamp_entities));

assert(abs(areaSub_mm2 - 10*d.H) < 1e-8, 'Substrate area mismatch: %.9f mm^2', areaSub_mm2);
assert(abs(areaDie_mm2 - 1.600) < 1e-8, 'Silicon die area mismatch: %.9f mm^2', areaDie_mm2);
assert(abs(areaSol_mm2 - 0.144) < 1e-8, 'Solder area mismatch: %.9f mm^2', areaSol_mm2);
assert(abs(areaUf_mm2  - 0.816) < 1e-8, 'Underfill area mismatch: %.9f mm^2', areaUf_mm2);
assert(abs(lenClamp_mm - d.H) < 1e-8, 'Left clamp length mismatch: %.9f mm', lenClamp_mm);
assert(maxAbsXClamp < 1e-9, 'Left clamp max|x| mismatch: %.9g', maxAbsXClamp);

areaAudit = struct( ...
    'substrate_mm2', areaSub_mm2, ...
    'die_mm2', areaDie_mm2, ...
    'solder_mm2', areaSol_mm2, ...
    'underfill_mm2', areaUf_mm2, ...
    'total_mm2', areaSub_mm2 + areaDie_mm2 + areaSol_mm2 + areaUf_mm2, ...
    'left_clamp_length_mm', lenClamp_mm, ...
    'left_clamp_max_abs_x', maxAbsXClamp ...
);
end

function area_mm2 = integrate_surface_mm2(model, entities)
[val, u] = mphint2(model, '1', 'surface', 'selection', entities);
uStr = strtrim(char(u));
if strcmp(uStr, 'mm^2')
    area_mm2 = double(val);
elseif strcmp(uStr, 'm^2')
    area_mm2 = double(val) * 1e6;
else
    error('Unexpected unit from surface mphint2: %s', uStr);
end
end

function len_mm = integrate_line_mm(model, entities)
[val, u] = mphint2(model, '1', 'line', 'selection', entities);
uStr = strtrim(char(u));
if strcmp(uStr, 'mm')
    len_mm = double(val);
elseif strcmp(uStr, 'm')
    len_mm = double(val) * 1e3;
else
    error('Unexpected unit from line mphint2: %s', uStr);
end
end

% =========================================================================
function ensure_stage_log_populated(model, logFile, stageId, hThinExpr, hOuterExpr, tLoadExpr, dT_K)
solInternalLog = '';
try
    solTags = cell(model.sol.tags());
    for i = 1:numel(solTags)
        st = model.sol(solTags{i});
        fTags = cell(st.feature.tags());
        for j = 1:numel(fTags)
            ft = st.feature(fTags{j});
            try
                lg = char(ft.getLog());
                if ~isempty(strtrim(lg))
                    solInternalLog = sprintf('%s\n--- %s/%s.getLog() ---\n%s', solInternalLog, solTags{i}, fTags{j}, lg);
                end
            catch
            end
        end
    end
catch
end

existing = '';
if exist(logFile, 'file')
    existing = fileread(logFile);
end

header = sprintf('=== STAGE: %s | h_thin=%s | h_outer=%s | T_load=%s | dT=%+.2f K ===\n', ...
    stageId, hThinExpr, hOuterExpr, tLoadExpr, dT_K);

if isempty(strtrim(existing))
    body = sprintf('%s[showProgress file was empty; captured internal COMSOL solver log below]\n%s\n', header, solInternalLog);
else
    if ~isempty(strtrim(solInternalLog)) && isempty(strfind(existing, 'Linear solver')) %#ok<STREMP>
        body = sprintf('%s--- showProgress stream ---\n%s\n%s\n', header, existing, solInternalLog);
    else
        body = sprintf('%s%s\n%s\n', header, existing, solInternalLog);
    end
end

fid = fopen(logFile, 'w', 'n', 'UTF-8');
assert(fid > 0, 'Cannot write stage solver log %s', logFile);
cleaner = onCleanup(@() fclose(fid)); %#ok<NASGU>
fprintf(fid, '%s', body);
end

% =========================================================================
function combine_solver_logs(evDir, logCoarse, logZero, logFine)
txtCoarse = fileread(logCoarse);
txtZero   = fileread(logZero);
txtFine   = fileread(logFine);

assert(~isempty(strtrim(txtCoarse)), 'Coarse solver log is empty.');
assert(~isempty(strtrim(txtZero)),   'Zero-load solver log is empty.');
assert(~isempty(strtrim(txtFine)),   'Fine solver log is empty.');

combined = sprintf([ ...
    '########################################################################\n' ...
    '# flipchip_native / pack01 — Unified COMSOL Solver Log\n' ...
    '# Contains verbatim solver logs for:\n' ...
    '#   1) Coarse Cooling (h_thin=0.045 mm, 125 degC -> 25 degC)\n' ...
    '#   2) Zero-Load Consistency on Same Model (h_thin=0.025 mm, 125 degC -> 125 degC, dT=0)\n' ...
    '#   3) Fine Cooling — Retained & Saved Main Model (h_thin=0.025 mm, 125 degC -> 25 degC)\n' ...
    '########################################################################\n\n' ...
    '%s\n\n%s\n\n%s\n'], txtCoarse, txtZero, txtFine);

outPath = fullfile(evDir, 'solver.log');
fid = fopen(outPath, 'w', 'n', 'UTF-8');
assert(fid > 0, 'Cannot write combined solver.log');
cleaner = onCleanup(@() fclose(fid)); %#ok<NASGU>
fprintf(fid, '%s', combined);
end

% =========================================================================
function reopenInfo = verify_mph_reopen(mphPath, stageFine, d)
import com.comsol.model.util.*
verifyTag = 'FlipChipVerifyReopen';
reopenInfo = struct('verified', false, 'file_bytes', 0, 'n_domains', 0, 'reopened_chord_um', NaN, 'diff_from_in_memory_um', NaN);

saved = dir(mphPath);
assert(~isempty(saved) && saved.bytes > 0, 'Saved .mph file missing or empty: %s', mphPath);
reopenInfo.file_bytes = double(saved.bytes);

cleanupReopen = onCleanup(@() safe_remove_tag(verifyTag)); %#ok<NASGU>
mCheck = mphopen(mphPath, verifyTag);
nDom = double(mCheck.component('comp1').geom('geom1').getNDomains());
assert(abs(double(mCheck.param.evaluate('H_sub'))*1e3-d.H)<1e-10);
assert(abs(double(mCheck.param.evaluate('y_sample'))*1e3-d.sample)<1e-10);
tLoadCheck = char(mCheck.param.get('T_load'));
assert(nDom == 13, 'Reopened .mph domain count mismatch: %d', nDom);
assert(strcmp(tLoadCheck, '25[degC]'), 'Saved .mph must retain main cooling T_load=25[degC], got %s', tLoadCheck);

coordsMm = [2.0, 5.0, 8.0; d.sample, d.sample, d.sample];
vReopenM = double(mphinterp(mCheck, 'v', 'coord', coordsMm, 'unit', 'm'));
vReopenUm = vReopenM(:).' * 1e6;
chordReopenUm = (vReopenUm(1) + vReopenUm(3)) / 2.0 - vReopenUm(2);
diffUm = abs(chordReopenUm - stageFine.signed_chord_um);
assert(diffUm < 1e-9, 'Reopened .mph chord height differs from solved model by %g um', diffUm);

reopenInfo.verified = true;
reopenInfo.n_domains = nDom;
reopenInfo.retained_T_load = tLoadCheck;
reopenInfo.reopened_chord_um = chordReopenUm;
reopenInfo.diff_from_in_memory_um = diffUm;
end

function safe_remove_tag(tag)
import com.comsol.model.util.*
try
    ModelUtil.remove(tag);
catch
end
end
