function d = load_case(root)
% Read the immutable, resolved single-case input. Never accept derived overrides.
d = jsondecode(fileread(fullfile(root,'specs','resolved.json')));
t = jsondecode(fileread(fullfile(root,'specs','thresholds.json')));
H = d.H;
assert(isscalar(H) && isfinite(H) && H >= 0.4 && H <= 0.6);
assert(abs(d.bottom-H-0.12)<1e-12 && abs(d.top-H-0.32)<1e-12);
assert(abs(d.sample-H-0.22)<1e-12 && abs(d.total-(10*H+2.56))<1e-12);
assert(t.floor_um==0.05 && t.relative==0.05 && t.zero_um==0.001 && t.level==3);
d.limits=t;
end
