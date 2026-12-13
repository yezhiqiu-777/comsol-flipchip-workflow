function cfg = config_pack()
%CONFIG_PACK Configuration for flipchip_native / pack01 (no hardcoded private paths).

srcDir = fileparts(mfilename('fullpath'));
projectRoot = fileparts(srcDir);

mliDir = getenv('COMSOL_FLIPCHIP_MLI');
assert(~isempty(mliDir), 'Environment variable COMSOL_FLIPCHIP_MLI must be set by launcher.');

portStr = getenv('COMSOL_FLIPCHIP_PORT');
assert(~isempty(portStr), 'Environment variable COMSOL_FLIPCHIP_PORT must be set by launcher.');
portNum = str2double(portStr);
assert(isfinite(portNum) && portNum > 0 && portNum <= 65535, 'Invalid COMSOL_FLIPCHIP_PORT: %s', portStr);

runTag = getenv('COMSOL_FLIPCHIP_TAG');
if isempty(runTag)
    runTag = 'manual';
end

cfg = struct();
cfg.d = load_case(projectRoot);
cfg.pack_id = 'pack01';
cfg.project_name = 'flipchip_native';
cfg.project_root = projectRoot;
cfg.specs_dir = fullfile(projectRoot, 'specs');
cfg.src_dir = srcDir;
cfg.run_dir = fullfile(projectRoot, 'runs', 'pack01');
cfg.evidence_dir = fullfile(projectRoot, 'evidence', 'pack01');
cfg.figures_dir = fullfile(cfg.evidence_dir, 'figures');
cfg.mph_path = fullfile(cfg.run_dir, 'flipchip_pack01.mph');

cfg.comsol_mli = mliDir;
cfg.port = portNum;
cfg.run_tag = runTag;
cfg.model_tag = 'FlipChipNativePack01';

if ~exist(cfg.run_dir, 'dir'), mkdir(cfg.run_dir); end
if ~exist(cfg.evidence_dir, 'dir'), mkdir(cfg.evidence_dir); end
if ~exist(cfg.figures_dir, 'dir'), mkdir(cfg.figures_dir); end
end
