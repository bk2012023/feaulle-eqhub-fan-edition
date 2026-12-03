import assert from 'node:assert/strict';
import test from 'node:test';
import service from '../service.cjs';

test('personal, public and hardware requests accept only their own routes and methods', () => {
  const id = '34c10554-b993-4972-8ab3-dd20335af42f';
  for (const [route,method] of [
    ['/frontend/home/search/scene?product_ids=6&page=1','public'],
    ['/frontend/eqs/'+id,'GET'],
    ['/eq/tuning/config/6?type=product&device_id=6','GET'],
    ['/frontend/personal/eq-configs?page=2','GET'],
    ['/eq/published-eqs/'+id+'/author','GET'],
    ['/frontend/personal/eqs/'+id,'DELETE'],
    ['/frontend/personal/eq-basic-mode?eq_id=32','DELETE'],
    ['/eq/tuning/encode','POST']
  ]) assert.equal(service.validatePath(route,method),route);
  for (const [route,method] of [
    ['/eq/tuning/encode','public'],
    ['/frontend/personal/eq-configs','public'],
    ['/frontend/eqs/'+id,'DELETE'],
    ['//third-party.example/path','GET'],
    ['/../frontend/personal/eqs/'+id,'DELETE']
  ]) assert.throws(() => service.validatePath(route,method));
});
