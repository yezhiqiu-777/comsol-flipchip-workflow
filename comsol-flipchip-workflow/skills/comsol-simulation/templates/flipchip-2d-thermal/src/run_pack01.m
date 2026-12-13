function run_pack01()
%RUN_PACK01 Single entrypoint for flipchip_native / pack01 via COMSOL LiveLink for MATLAB.

tStart = tic;
cfg = config_pack();

addpath(cfg.comsol_mli);
import com.comsol.model.*
import com.comsol.model.util.*

fprintf('Connecting to COMSOL mphserver on isolated port %d...\n', cfg.port);
mphstart(cfg.port);
cleanupGuard = onCleanup(@() safe_disconnect(cfg.model_tag)); %#ok<NASGU>

[model, metaBuild] = build_model(cfg);
results = solve_model(model, cfg, metaBuild);
totalWallS = toc(tStart);
export_evidence(model, cfg, results, totalWallS);

fprintf('PACK01_SUMMARY %s\n', jsonencode(results.gates));
end

function safe_disconnect(modelTag)
import com.comsol.model.util.*
try
    ModelUtil.showProgress(false);
catch
end
try
    ModelUtil.remove(modelTag);
catch
end
try
    ModelUtil.disconnect();
catch
end
end
