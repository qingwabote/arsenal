#if defined(_SKINNING_ON)
#include "Skinning.hlsl"
#endif

// Clip-space depth added past the far plane; larger leaves thinner slivers
#define VERTEX_DISCARD_DEPTH 10000.0

Varyings vert (Attributes input)
{
    Varyings output = (Varyings)0;

    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_TRANSFER_INSTANCE_ID(input, output);

    float3 positionOS = input.positionOS.xyz;
    #if defined(_SKINNING_ON)
    SkinningDeform(positionOS, input.normalOS, input.indices, input.weights, _JointMap, _JointMap_TexelSize.z, _JointMap_TexelSize.x, UNITY_ACCESS_INSTANCED_PROP(PerInstance, _JointOffset));
    #endif
    float3 positionWS = TransformObjectToWorld(positionOS);

    output.uv = input.texcoord;
    output.positionWS = positionWS;
    output.normalWS = TransformObjectToWorldNormal(input.normalOS);
    output.positionHCS = TransformWorldToHClip(positionWS);
    if (VertexTest(input.texcoord))
    {
        // A discarded vertex keeps x, y, w, so it stays where it was on screen and the far-plane clip removes its triangles instead of the screen edges
        #if UNITY_REVERSED_Z
        // Reversed-Z platforms have the far plane at z = 0, not z = w
        output.positionHCS.z = -VERTEX_DISCARD_DEPTH;
        #else
        output.positionHCS.z = output.positionHCS.w + VERTEX_DISCARD_DEPTH;
        #endif
    }
    return output;
}

float4 frag (Varyings input) : SV_Target
{
    UNITY_SETUP_INSTANCE_ID(input);

    float3 normalWS = normalize(input.normalWS);

    half4 color = UNITY_ACCESS_INSTANCED_PROP(PerInstance, _BaseColor);
    color *= SAMPLE_TEXTURE2D(_BaseMap, sampler_BaseMap, input.uv);

    half4 albedo = CalculateSurface(color, input.uv);

    Lighting lighting = (Lighting)0;
    half3 V = GetWorldSpaceNormalizeViewDir(input.positionWS);

    Light light = GetMainLight();
#ifdef _LIGHT_LAYERS
    uint meshRenderingLayers = asuint(unity_RenderingLayer.x);
    if (meshRenderingLayers == 0)
    {
        meshRenderingLayers = 0xFFFFFFFFu;
    }
    if ((light.layerMask & meshRenderingLayers) != 0)
#endif
    {
        lighting.color = light.color;
        lighting.diffuse += saturate(dot(normalWS, light.direction));
        float3 H = SafeNormalize(float3(light.direction) + float3(V));
        half NdotH = saturate(dot(normalWS, H));
        lighting.specular += pow(float(NdotH), float(exp2(10 * _Smoothness + 1))); // Half produces banding, need full precision
    }

    // the LIGHT_LOOP_BEGIN macro requires the InputData struct
    InputData inputData = (InputData)0;
    inputData.positionWS = input.positionWS;
    inputData.normalizedScreenSpaceUV = GetNormalizedScreenSpaceUV(input.positionHCS);

    uint lightCount = GetAdditionalLightsCount();
    LIGHT_LOOP_BEGIN(lightCount)
    Light additionalLight = GetAdditionalLight(lightIndex, input.positionWS);
#ifdef _LIGHT_LAYERS
    if ((additionalLight.layerMask & meshRenderingLayers) != 0)
#endif
    {
        lighting.color += additionalLight.color * additionalLight.distanceAttenuation;
        lighting.diffuse += saturate(dot(normalWS, additionalLight.direction)) * additionalLight.distanceAttenuation;
        float3 additionalH = SafeNormalize(float3(additionalLight.direction) + float3(V));
        half additionalNdotH = saturate(dot(normalWS, additionalH));
        lighting.specular += pow(float(additionalNdotH), float(exp2(10 * _Smoothness + 1))) * additionalLight.distanceAttenuation;
    }
    LIGHT_LOOP_END

    return albedo * half4(CalculateLighting(lighting, V, normalWS), 1.0);
}