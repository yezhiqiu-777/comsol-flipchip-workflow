function export_saved_profile
% Reopen a verified fine cooling solution and evaluate only the frozen 161-point profile.
out = getenv('P1C_POST_ROOT');
q = jsondecode(fileread(fullfile(out,'request.json')));
addpath(getenv('P1C_MLI'));
import com.comsol.model.util.*
assert(strcmp(version,q.matlab_version),'MATLAB version changed');
port = str2double(getenv('P1C_PORT'));
assert(isfinite(port) && port>=1 && port<=65535 && port==floor(port));
mphstart(port);
tag = ['Post_' q.post_id];
cleanup = onCleanup(@() disconnect_owned(tag)); %#ok<NASGU>
assert(strcmp(char(mphversion),q.comsol_version),'COMSOL version changed');
m = mphopen(fullfile(out,'scratch','source.mph'), tag, '-nostore');
assert(double(m.component('comp1').geom('geom1').getNDomains())==13);
assert(abs(double(m.param.evaluate('H_sub'))*1000-q.H_mm)<1e-10);
assert(abs(double(m.param.evaluate('y_sample'))*1000-q.sample_y_mm)<1e-10);
assert(strcmp(char(m.param.get('T_ref')),'125[degC]'));
assert(strcmp(char(m.param.get('T_load')),'25[degC]'));
x = linspace(1,9,161);
y = repmat(q.sample_y_mm,size(x));
coords = [x;y];
xr = mphinterp(m,'x','coord',coords,'unit','mm');
yr = mphinterp(m,'y','coord',coords,'unit','mm');
u = mphinterp(m,'u','coord',coords,'unit','m');
v = mphinterp(m,'v','coord',coords,'unit','m');
assert(all(isfinite([xr(:);yr(:);u(:);v(:)])) && numel(u)==161 && numel(v)==161);
assert(max(abs(xr(:)-x(:)))<1e-9 && max(abs(yr(:)-y(:)))<1e-9);
fid = fopen(fullfile(out,'scratch','profile.tsv'),'w','n','UTF-8');
assert(fid>=0);
closer = onCleanup(@() fclose(fid)); %#ok<NASGU>
fprintf(fid,'%.17g\t%.17g\t%.17g\t%.17g\n',[xr(:),yr(:),u(:),v(:)].');
end

function disconnect_owned(tag)
import com.comsol.model.util.*
try
  ModelUtil.remove(tag);
catch
end
ModelUtil.disconnect();
end
