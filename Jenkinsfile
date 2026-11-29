pipeline {
  agent { label 'travelmemory-srilekha' }          // never the built-in node

  options {
    timestamps()
    timeout(time: 40, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '15'))
    disableConcurrentBuilds()                     // two pushes never race
  }

  environment {
    AWS_REGION    = 'ap-south-1'
    ACCOUNT_ID    = '550959117043'
    REGISTRY      = "${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
    BACKEND_REPO  = 'travelmemory-backend'
    FRONTEND_REPO = 'travelmemory-frontend'
  }

  stages {
    stage('Checkout') {
      steps {
        checkout scm
        script {
          env.GIT_SHA   = sh(script: 'git rev-parse --short=7 HEAD', returnStdout: true).trim()
          env.IMAGE_TAG = "${env.BUILD_NUMBER}-${env.GIT_SHA}"      // e.g. 42-a1b2c3d
        }
        sh 'echo "Building $IMAGE_TAG on $(hostname)"'
      }
    }

    stage('Quality gates') {
      failFast true
      parallel {
        stage('backend') {
          steps {
            dir('backend') {
              sh 'npm ci'
              sh 'node --check index.js'                         // syntax check
              sh 'npm audit --omit=dev --audit-level=high'       // runtime dependencies
            }
          }
        }
        stage('frontend') {
          steps {
            dir('frontend') {
              sh 'npm ci'
              sh 'CI=true npm test -- --watchAll=false'          // runs src/format.test.js
              catchError(buildResult: 'UNSTABLE', stageResult: 'UNSTABLE') {
                sh 'npm audit --omit=dev --audit-level=critical'
              }
            }
          }
        }
        stage('Dockerfile lint') {
          steps {
            sh 'hadolint --failure-threshold error backend/Dockerfile frontend/Dockerfile'
          }
        }
        stage('Secret scan') {
          steps {
            sh 'docker run --rm -v "$PWD:/repo" zricethezav/gitleaks:latest detect --source /repo --no-banner'
          }
        }
      }
    }

    stage('Build images') {
      failFast true
      parallel {
        stage('backend image') {
          steps {
            sh '''
              docker build --pull \
                --label org.opencontainers.image.revision=$GIT_SHA \
                -t $REGISTRY/$BACKEND_REPO:$IMAGE_TAG backend
            '''
          }
        }
        stage('frontend image') {
          steps {
            sh '''
              docker build --pull \
                --build-arg REACT_APP_BACKEND_URL=/ \
                --label org.opencontainers.image.revision=$GIT_SHA \
                -t $REGISTRY/$FRONTEND_REPO:$IMAGE_TAG frontend
            '''
          }
        }
      }
    }

    stage('Scan images') {
      parallel {
        stage('scan backend') {
          steps {
            sh '''
              trivy image --cache-dir $HOME/.trivy-cache --ignore-unfixed \
                --severity CRITICAL --exit-code 1 $REGISTRY/$BACKEND_REPO:$IMAGE_TAG
            '''
            catchError(buildResult: 'UNSTABLE', stageResult: 'UNSTABLE') {
              sh '''
                trivy image --cache-dir $HOME/.trivy-cache --ignore-unfixed \
                  --severity HIGH --exit-code 1 --format table -o trivy-backend.txt \
                  $REGISTRY/$BACKEND_REPO:$IMAGE_TAG
              '''
            }
          }
        }
        stage('scan frontend') {
          steps {
            sh '''
              trivy image --cache-dir $HOME/.trivy-cache --ignore-unfixed \
                --severity CRITICAL --exit-code 1 $REGISTRY/$FRONTEND_REPO:$IMAGE_TAG
            '''
            catchError(buildResult: 'UNSTABLE', stageResult: 'UNSTABLE') {
              sh '''
                trivy image --cache-dir $HOME/.trivy-cache --ignore-unfixed \
                  --severity HIGH --exit-code 1 --format table -o trivy-frontend.txt \
                  $REGISTRY/$FRONTEND_REPO:$IMAGE_TAG
              '''
            }
          }
        }
      }
      post {
        always {
          archiveArtifacts artifacts: 'trivy-*.txt', allowEmptyArchive: true
        }
      }
    }

    stage('Push to ECR') {
      steps {
        withCredentials([aws(credentialsId: 'aws-srilekha',
                             accessKeyVariable: 'AWS_ACCESS_KEY_ID',
                             secretKeyVariable: 'AWS_SECRET_ACCESS_KEY')]) {
          sh 'aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $REGISTRY'
          script {
            parallel(
              backend:  { sh 'docker push $REGISTRY/$BACKEND_REPO:$IMAGE_TAG' },
              frontend: { sh 'docker push $REGISTRY/$FRONTEND_REPO:$IMAGE_TAG' }
            )
          }
        }
        sh 'echo "$IMAGE_TAG" > image-tag.txt'
        archiveArtifacts artifacts: 'image-tag.txt'
      }
    }
  }

  post {
    always {
      script {
        if (currentBuild.currentResult != 'FAILURE') {
          build job: 'learners-srilekha/travelmemory-cd-srilekha', wait: false, parameters: [
            string(name: 'IMAGE_TAG', value: env.IMAGE_TAG),
            string(name: 'DEPLOY_TARGET', value: 'ec2')
          ]
        }
      }
    }
  }
}
