#include <metal_stdlib>
using namespace metal;
struct V{float4 pos [[position]];float2 uv;};
vertex V vertex_main(uint i [[vertex_id]]){float2 uv=float2((i<<1)&2,i&2);return {float4(uv*2.-1.,0,1),uv};}
constant float tau=6.28318530718;
float hash(float2 p){float3 a=fract(p.xyx*.1031);a+=dot(a,a.yzx+33.33);return fract((a.x+a.y)*a.z);}
float n(float2 p){float2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(hash(i),hash(i+float2(1,0)),f.x),mix(hash(i+float2(0,1)),hash(i+1.),f.x),f.y);}
float g(float x){return exp(-x*x);}
float mote(float2 uv,float px,float scale,float seed){
    float2 grid=uv*scale+seed;
    float2 cell=floor(grid),local=fract(grid)-.5;
    float2 delta=local-(float2(hash(cell+19.1),hash(cell+31.7))-.5)*.73;
    float size=.049+.105*hash(cell+51.);
    float width=sqrt(size*size+px*px*scale*scale*.42);
    return exp(-dot(delta,delta)/(width*width))*size*size/(width*width)*(.25+1.24*hash(cell+9.));
}
fragment float4 fragment_main(V in [[stage_in]],constant float &sec [[buffer(0)]]){
    float2 p=(in.uv-.5)*float2(abs(dfdy(in.uv.y)/dfdx(in.uv.x)),1.);
    float px=fwidth(p.y),t=tau*sec/80.;
    float cycle=240.*fract(sec/240.);
    float phase=saturate((cycle-56.)/24.);
    float internal=saturate((cycle-182.)/26.);
    float3 col=float3(.012,.021,.033);
    col+=float3(.39,.48,.55)*mote(p,px,57.,42.)*.16*pow(hash(floor(p*57.+42.)+39.),5.);
    float2 q=p-float2(.095,.013);
    q=float2(.967*q.x+.254*q.y,-.254*q.x+.967*q.y);
    float3 ice=float3(.45,.82,.86),pearl=float3(1.,.93,.78),gold=float3(.98,.49,.23);
    for(int l=0;l<3;l++){
        float z=float(l),ph=t+.86*z;
        float2 pos=q+float2(.014*sin(ph),.011*cos(ph))*(.75+.22*z);
        float2 flow=pos+float2(.048*sin(5.*pos.y+.45*sin(ph)),.031*sin(pos.x*8.+.45*cos(ph)));
        float2 turbulence=float2(n(flow*5.6+8.2),n(flow*6.3+35.))-.5;
        flow+=.081*turbulence+.011*(float2(n(flow*23.),n(flow*19.+13.))-.5);
        float2 e=(flow-float2(.082,.023))/float2(.387,.283);
        float angle=atan2(e.y,e.x),rad=length(e);
        float shell=rad-(.91+.034*sin(3.*angle+.3*sin(ph))+.030*z);
        float arc=smoothstep(-.62,.68,e.x/max(.01,rad));
        float density=arc*(1.16*g(shell/.017)+.61*g(shell/.042)+.40*g((shell+.14+.064*sin(angle*4.))/.065)+.24*g(shell/.19));
        // Fold fine, disordered streams back from the advancing pressure front.
        float tails=0.;
        for(int j=0;j<9;j++){
            float f=float(j)/8.,rand=hash(float2(j,51));
            float center=(f-.5)*.47+.057*sin(flow.x*(5.+rand*3.)+f*4.+.35*sin(ph))+
                         .064*sin(flow.x*9.+f*6.+rand)*(1.-smoothstep(-.65,.18,flow.x));
            center+=.055*sin(3.*flow.x+4.*f);
            float d=flow.y-center;
            float w=.007+.012*rand+.012*smoothstep(-.56,.23,flow.x);
            float extent=smoothstep(-.95+.22*rand,-.38+.14*rand,flow.x)*(1.-smoothstep(.13,.43,flow.x));
            tails+=g(d/w)*extent*(.18+.55*n(flow*float2(8.,19.)+j));
        }
        density+=tails;
        float striation=sin(220.*flow.y+12.*sin(flow.x*6.+z)+7.*n(flow*14.));
        density*=.79+.43*pow(.5+.5*striation,4.);
        float grain=n(flow*16.+5.)*.48+n(flow*37.)*.32+n(flow*89.)*.20;
        density*=.28+1.56*grain*grain;
        float2 coords=pos+float2(.018*cos(ph+4.*pos.y),.012*sin(ph+5.*pos.x))+
                      .014*turbulence;
        float dots=mote(coords,px,142.+29.*z,6.*z)+.79*mote(coords,px,346.+61.*z,38.+z)
                   +.53*mote(coords,px,690.+47.*z,76.+z);
        float3 tint=mix(ice,pearl,saturate(.18+.62*arc+.27*(grain-.5)));
        col+=tint*density*(dots*2.1+.046);
    }
    // A single red point enters from the right, then fades into the current.
    float arrival=smoothstep(.03,.69,phase);
    float2 guest=mix(float2(.64,.112),float2(.31,.041),arrival);
    float arrivalLight=smoothstep(.02,.18,phase)*(1.-smoothstep(.69,.91,phase));
    // Another mote remains in the same current while its color changes.
    float2 resident=float2(-.19,-.012)+.013*float2(sin(t),cos(t));
    float internalLight=smoothstep(.12,.38,internal)*(1.-smoothstep(.53,.80,internal));
    float3 red=float3(.98,.14,.13);
    for(int event=0;event<2;event++){
        float2 center=event==0?guest:resident;
        float activity=event==0?arrivalLight:internalLight;
        float d=length(q-center);
        if(event==1)col+=ice*.42*(1.-activity)*g(d/.0015);
        col+=red*activity*(1.25*g(d/.00215)+.11*g(d/.0042));
        // A few native motes lean into the current and quietly resume their drift.
        float2 home=event==0?float2(.32,.039):resident;
        for(int j=0;j<5;j++){
            float f=float(j)/4.;
            float2 offset=float2((f-.5)*.080,.020*sin(3.8*f+t+.8*event));
            float response=activity*(event==0?arrival:1.);
            float2 drift=home+offset*(1.-.24*response)+float2(0.,.006*cos(t+f));
            col+=ice*(.23+.08*response)*g(length(q-drift)/.0013);
        }
    }
    col=1.-exp(-col*1.29);
    return float4(pow((col+.055)/1.055,float3(2.4)),1.);
}
